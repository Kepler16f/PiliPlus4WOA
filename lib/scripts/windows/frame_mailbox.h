#pragma once

#include <array>
#include <atomic>
#include <cstdint>
#include <mutex>

// Four textures on one immediate context. A single D3D11 fence numbers
// submissions in GPU order. Only the render worker calls write_slot/Commit.
class FrameMailbox {
 public:
  int write_slot() const { return write_; }

  void Commit(uint64_t submitted, uint64_t gpu_completed) {
    std::lock_guard<std::mutex> guard(mutex_);
    sequence_[write_] = submitted;
    const int displayed = displayed_.load(std::memory_order_relaxed);
    // Reserve the displayed slot and the latest submission (including a
    // paused video's final frame). Of the two others, keep the best ready
    // frame or the oldest pending one, so a slow fence can actually mature.
    std::array<int, 2> candidates;
    int count = 0;
    for (int slot = 0; slot < 4; ++slot) {
      if (slot != displayed && slot != write_) candidates[count++] = slot;
    }
    const auto a = sequence_[candidates[0]], b = sequence_[candidates[1]];
    const auto shown = sequence_[displayed];
    bool keep_first;
    if (a <= shown || b <= shown) {
      keep_first = a > b;
    } else if (a <= gpu_completed && b <= gpu_completed) {
      keep_first = a > b;
    } else {
      // Either the older one is already ready, or it will be ready first.
      keep_first = a < b;
    }
    write_ = candidates[keep_first ? 1 : 0];
  }

  int Acquire(uint64_t gpu_completed) {
    // The raster thread can always reuse the displayed texture immediately.
    // No lock is held across rendering, waiting for a fence, or Flutter calls.
    std::unique_lock<std::mutex> guard(mutex_, std::try_to_lock);
    int newest = displayed_.load(std::memory_order_relaxed);
    if (guard.owns_lock()) {
      for (int slot = 0; slot < 4; ++slot) {
        if (slot != write_ && sequence_[slot] <= gpu_completed &&
            sequence_[slot] > sequence_[newest]) {
          newest = slot;
        }
      }
      displayed_.store(newest, std::memory_order_relaxed);
    }
    return newest;
  }

 private:
  std::array<uint64_t, 4> sequence_{};
  std::mutex mutex_;
  std::atomic<int> displayed_{2};
  int write_ = 0;
};
