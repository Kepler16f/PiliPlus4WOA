#include "../../lib/scripts/windows/frame_mailbox.h"

#include <cstdlib>
#include <iostream>

// Drive the actual slot selector with a delayed GPU and independent Flutter
// callbacks. Record which frame each texture contains at the time of sampling.
bool playback(uint64_t lag, uint64_t sample_period) {
  FrameMailbox mailbox;
  std::array<uint64_t, 4> contents{};
  int displayed = mailbox.Acquire(0);
  uint64_t shown = 0;
  constexpr uint64_t end = 2000;
  for (uint64_t frame = 1; frame <= end; ++frame) {
    const int write = mailbox.write_slot();
    if (write == displayed) return false;
    contents[write] = frame;
    const auto completed = frame > lag ? frame - lag : 0;
    mailbox.Commit(frame, completed);
    if (frame % sample_period != 0) continue;
    displayed = mailbox.Acquire(completed);
    const auto next = contents[displayed];
    if (next < shown || next > completed) return false;
    if (frame > 2 * (lag + sample_period) && next == 0) return false;
    if (frame - next > 2 * (lag + sample_period) + 1) return false;
    shown = next;
  }
  // No further producer callback after pausing. Once its fence signals,
  // Flutter must still be able to pick up the final frame.
  return contents[mailbox.Acquire(end)] == end;
}

int main() {
  for (uint64_t lag : {0, 1, 2, 7, 30, 100}) {
    for (uint64_t period : {1, 3, 17, 120, 2001}) {
      if (!playback(lag, period)) {
        std::cerr << "Frame delivery failed at lag=" << lag
                  << ", sampling period=" << period << '\n';
        return EXIT_FAILURE;
      }
    }
  }
  return EXIT_SUCCESS;
}
