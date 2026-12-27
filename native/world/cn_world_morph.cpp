// Same-speaker style blend for Crimson Noir, the method of VOICEVOX ENGINE's synthesis_morphing
// (voicevox_engine/morphing/morphing.py): both styles are synthesised from ONE AudioQuery (identical timing),
// analysed with WORLD (M. Morise, modified BSD), and resynthesised with the base style's F0 and aperiodicity and
// the spectral envelopes mixed linearly: sp = base * (1 - rate) + target * rate.
// F0: Harvest (as VOICEVOX ENGINE) or DIO + StoneMask (faster); frame period in ms.
#include <cstdlib>
#include <cstring>
#include <vector>

#include "world/cheaptrick.h"
#include "world/d4c.h"
#include "world/dio.h"
#include "world/harvest.h"
#include "world/stonemask.h"
#include "world/synthesis.h"

#if defined(_WIN32)
#define CN_WORLD_API __declspec(dllexport)
#else
#define CN_WORLD_API __attribute__((visibility("default")))
#endif

extern "C" {

CN_WORLD_API int cn_world_version(void) { return 1; }

// Returns 0 on success; out has n samples (same length as the inputs).
CN_WORLD_API int cn_world_morph(const double* base, const double* target, int n, int fs, double rate,
                                                         int use_harvest, double frame_period, double* out) {
  if (!base || !target || !out || n <= 0 || fs <= 0 || rate < 0.0 || rate > 1.0 || frame_period <= 0) return 1;
  const int frames = use_harvest ? GetSamplesForHarvest(fs, n, frame_period) : GetSamplesForDIO(fs, n, frame_period);
  std::vector<double> t(frames), f0b(frames), f0t(frames), tmp(frames);
  auto f0 = [&](const double* x, std::vector<double>& f) {
    if (use_harvest) {
      HarvestOption o;
      InitializeHarvestOption(&o);
      o.frame_period = frame_period;
      Harvest(x, n, fs, &o, t.data(), f.data());
    } else {
      DioOption o;
      InitializeDioOption(&o);
      o.frame_period = frame_period;
      o.speed = 1;
      Dio(x, n, fs, &o, t.data(), tmp.data());
      StoneMask(x, n, fs, t.data(), tmp.data(), frames, f.data());
    }
  };
  f0(base, f0b);
  f0(target, f0t);
  CheapTrickOption co;
  InitializeCheapTrickOption(fs, &co);
  const int bins = co.fft_size / 2 + 1;
  std::vector<double> spb(static_cast<size_t>(frames) * bins), spt(static_cast<size_t>(frames) * bins), ap(static_cast<size_t>(frames) * bins);
  std::vector<double*> pb(frames), pt(frames), pa(frames);
  for (int i = 0; i < frames; ++i) {
    pb[i] = &spb[static_cast<size_t>(i) * bins];
    pt[i] = &spt[static_cast<size_t>(i) * bins];
    pa[i] = &ap[static_cast<size_t>(i) * bins];
  }
  CheapTrick(base, n, fs, t.data(), f0b.data(), frames, &co, pb.data());
  CheapTrick(target, n, fs, t.data(), f0t.data(), frames, &co, pt.data());
  D4COption dop;
  InitializeD4COption(&dop);
  D4C(base, n, fs, t.data(), f0b.data(), frames, co.fft_size, &dop, pa.data());
  for (size_t k = 0; k < spb.size(); ++k) spb[k] = spb[k] * (1.0 - rate) + spt[k] * rate;
  Synthesis(f0b.data(), frames, pb.data(), pa.data(), co.fft_size, frame_period, fs, n, out);
  return 0;
}

}  // extern "C"
