package batsiee

import "core:math"
import "core:log"

StateTransition :: struct($T: typeid) {
  traveling: bool,
  to: T,
  time_acc: f32,
  time_total: f32,
  progress: f32,
}

StateMachine :: struct($T: typeid) {
  state_progress: [T]f32,
  in_transition_times: [T]f32,
  current: T,
  transition: StateTransition(T),
  entered: Maybe(T),
  exited: Maybe(T),
}

sm_init :: proc {
  sm_init_default,
  sm_init_with_state,
}

sm_init_default :: proc(sm: ^StateMachine($T), states: []T, transition_times: []f32) {
  sm_init_with_state(sm, states, transition_times, nil)
}

sm_init_with_state :: proc(sm: ^StateMachine($T), states: []T, transition_times: []f32, initial_state: Maybe(T)) {
  assert(sm != nil)
  assert(len(states) == len(transition_times))
  assert(len(states) > 0)

  sm.state_progress = {}
  sm.in_transition_times = {}

  for i in 0..<len(states) {
    state := states[i]
    time := transition_times[i]
    sm.state_progress[state] = 0
    sm.in_transition_times[state] = time
  }

  sm.current = initial_state.? or_else states[0]
  sm.entered = sm.current
}

sm_update :: proc(sm: ^StateMachine($T), dt: f32) {
  assert(sm != nil)
  if !sm.transition.traveling {
    sm.entered = nil
    sm.exited = nil
    return
  }
  sm.transition.time_acc += dt
  sm.transition.progress = math.clamp(sm.transition.time_acc / sm.transition.time_total, 0, 1)
  sm.state_progress[sm.transition.to] = sm.transition.progress
  sm.state_progress[sm.current] = 1 - sm.transition.progress
  if sm.transition.progress >= 1.0 {
    sm.entered = sm.transition.to
    sm.exited = sm.current

    sm.current = sm.transition.to
    sm.transition.traveling = false
  }
}

sm_travel :: proc(sm: ^StateMachine($T), to: T) -> bool {
  assert(sm != nil)
  if sm.transition.traveling || sm.current == to {
    // TODO: maybe add travel stacks
    // TODO: maybe allow re-entry
    return false
  }
  sm.entered = nil
  sm.exited = nil
  sm.transition = {
    traveling = true,
    progress = 0,
    time_acc = 0,
    time_total = sm.in_transition_times[to],
    to = to,
  }
  return true
}

sm_is_in_progress :: proc(sm: ^StateMachine($T), state: T) -> bool {
  assert(sm != nil)
  return sm.state_progress[state] != 0.0 || sm.transition.traveling && sm.transition.to == state
}

sm_is_entering :: proc(sm: ^StateMachine($T), state: T) -> bool {
  assert(sm != nil)
  return sm.transition.traveling && sm.transition.to == state
}

sm_is_exiting :: proc(sm: ^StateMachine($T), state: T) -> bool {
  assert(sm != nil)
  return sm.transition.traveling && sm.current == state
}
