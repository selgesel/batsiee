package batsiee

import "core:log"
import "core:mem"
import "base:runtime"
import rl "vendor:raylib"

run :: proc() -> Error {
  game := Game {
    assets_root = "assets",
  }

  game_init(&game) or_return
  defer game_destroy(&game)
  log.debug("Game initialized")

  for !game.exit_requested {
    dt := rl.GetFrameTime()
    game_update(&game, dt)
    game_render(&game, dt)
  }

  return nil
}

@export
run_main :: proc "c" () -> bool {
  context = runtime.default_context()

  context.allocator = emscripten_allocator()
  runtime.init_global_temporary_allocator(1 * mem.Megabyte)

  console_logger := log.create_console_logger()
  defer log.destroy_console_logger(console_logger)
  context.logger = console_logger

  err := run()
  if err != nil {
    log.fatalf("%s", error_string(err))
    return false
  }
  return true
}
