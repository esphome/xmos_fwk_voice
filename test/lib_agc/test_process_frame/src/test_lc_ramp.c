#include "test_process_frame.h"
#include "xmath/xmath.h"
#include <stdio.h>

// The loss control changes its gain in a ramp, with one gain value for each sample of a frame.
// This test moves the loss control through its four states: silence, near-end speech,
// double-talk and far-end speech. The AGC gain is fixed at 1, so the output sample divided by
// the input sample is the loss control gain of that sample. In each frame, this gain must be
// between the loss control gain before the frame and the loss control gain after the frame.
//
// The other loss control tests examine only the state of the AGC and the energy of the last
// frame. They do not find a ramp that applies a wrong gain.

// The rounding of an output sample changes its gain by 0.000005 at most. The smallest ramp
// step is 0.0001, which is 0.5% of lc_gain_min.
#define GAIN_TOLERANCE 0.00005f

struct lc_stage {
    const char *name;
    unsigned frames;
    float amplitude;      // Magnitude of each input sample, where 1.0 is full scale
    float ref_power;      // The aec_ref_power to set in the AGC meta-data
    float correlation;    // The aec_corr_factor to set in the AGC meta-data
    float_s32_t gain;     // The loss control gain at the end of the stage
};

static unsigned run_stage(agc_state_t *agc, const struct lc_stage *stage)
{
    int32_t input[AGC_FRAME_ADVANCE];
    int32_t output[AGC_FRAME_ADVANCE];
    unsigned ramp_frames = 0;

    agc_meta_data_t md;
    md.vnr_flag = AGC_META_DATA_NO_VNR;
    md.aec_ref_power = f32_to_float_s32(stage->ref_power);
    md.aec_corr_factor = f32_to_float_s32(stage->correlation);

    // All samples have the same magnitude, so the gain of each sample has the same precision.
    int32_t magnitude = (int32_t)(stage->amplitude * (float)INT32_MAX);
    for (unsigned idx = 0; idx < AGC_FRAME_ADVANCE; ++idx) {
        input[idx] = (idx & 1) ? -magnitude : magnitude;
    }

    for (unsigned frame = 0; frame < stage->frames; ++frame) {
        float gain_before = float_s32_to_float(agc->lc_gain);
        agc_process_frame(agc, output, input, &md);
        float gain_after = float_s32_to_float(agc->lc_gain);

        if (gain_before != gain_after) {
            ++ramp_frames;
        }

        float gain_min = (gain_before < gain_after) ? gain_before : gain_after;
        float gain_max = (gain_before < gain_after) ? gain_after : gain_before;

        for (unsigned idx = 0; idx < AGC_FRAME_ADVANCE; ++idx) {
            float gain = (float)output[idx] / (float)input[idx];
            if (gain < gain_min - GAIN_TOLERANCE || gain > gain_max + GAIN_TOLERANCE) {
                char message[128];
                snprintf(message, sizeof(message), "%s: frame %u, sample %u has gain %f, not between %f and %f",
                         stage->name, frame, idx, gain, gain_min, gain_max);
                TEST_FAIL_MESSAGE(message);
            }
        }
    }

    return ramp_frames;
}

void test_lc_ramp() {
    agc_state_t agc;
    agc_config_t conf = AGC_PROFILE_COMMS;
    conf.adapt = 0;
    conf.soft_clipping = 0;
    conf.gain = f32_to_float_s32(1);
    agc_init(&agc, &conf);

    // The loss control starts with lc_gain_max, so the first stage is a ramp down.
    const struct lc_stage stages[] = {
        {"silence, ramp down",     60, 0.0001f, 0.000000001f, 0,      conf.lc_gain_silence},
        {"near-end, ramp up",      40, 0.01f,   0.000000001f, 0,      conf.lc_gain_max},
        {"double-talk, ramp down", 40, 0.01f,   0.1f,         0.5f,   conf.lc_gain_double_talk},
        {"far-end, ramp down",     80, 0.0001f, 0.1f,         0.999f, conf.lc_gain_min},
        {"silence, ramp up",       80, 0.0001f, 0.000000001f, 0,      conf.lc_gain_silence},
    };

    for (unsigned idx = 0; idx < sizeof(stages) / sizeof(stages[0]); ++idx) {
        unsigned ramp_frames = run_stage(&agc, &stages[idx]);

        // Each stage must contain a ramp that ends at the gain of its state.
        TEST_ASSERT_NOT_EQUAL_MESSAGE(0, ramp_frames, stages[idx].name);
        TEST_ASSERT_EQUAL_FLOAT_MESSAGE(float_s32_to_float(stages[idx].gain), float_s32_to_float(agc.lc_gain), stages[idx].name);
    }
}
