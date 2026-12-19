// One stroke per input. Coordinates are points, timestamps seconds. Convert
// to inches for the profile and restore point units for the common scorer.
#include <chrono>
#include <iostream>
#include <vector>
#include "ink_stroke_modeler/stroke_modeler.h"

int main(int argc, char **argv) {
  namespace sm = ink::stroke_model;
  using Clock = std::chrono::steady_clock;
  const int repeats = argc > 1 ? std::stoi(argv[1]) : 1;
  sm::StrokeModelParams settings;
  settings.wobble_smoother_params.timeout = sm::Duration{.04};
  settings.wobble_smoother_params.speed_floor = 1.31f;
  settings.wobble_smoother_params.speed_ceiling = 1.44f;
  settings.sampling_params.min_output_rate = 180;
  settings.sampling_params.end_of_stroke_stopping_distance = .001f;
  settings.sampling_params.end_of_stroke_max_iterations = 20;
  constexpr float points = 72;
  std::vector<sm::Input> events;
  float x,y,p;
  double t;
  while (std::cin >> x >> y >> t >> p) {
    sm::Input e;
    e.event_type = sm::Input::EventType::kMove;
    e.position = sm::Vec2{x / points,y / points};
    e.time = sm::Time{t};
    e.pressure = p;
    events.push_back(e);
  }
  if (events.size() < 2) return 2;
  events.front().event_type = sm::Input::EventType::kDown;
  events.back().event_type = sm::Input::EventType::kUp;
  sm::StrokeModeler model;
  std::vector<sm::Result> result;
  std::vector<sm::Result> last(events.size());
  const auto start = Clock::now();
  for (int j = 0; j < repeats; ++j) {
    if (const auto status = model.Reset(settings); !status.ok()) { std::cerr << status; return 3; }
    result.clear();
    for (size_t i = 0; i < events.size(); ++i) {
      if (const auto status = model.Update(events[i],result); !status.ok() || result.empty()) {
        std::cerr << status; return 4;
      }
      last[i] = result.back();
    }
  }
  const auto elapsed = std::chrono::duration<double>(Clock::now()-start).count();
  std::cout << elapsed << " " << result.size() << "\n";
  for (const auto &s : last) std::cout << s.position.x * points << " " << s.position.y * points << " " << s.pressure << "\n";
}
