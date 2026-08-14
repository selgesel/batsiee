#+build !js

package batsiee

import "core:os"
import "core:path/filepath"
import "core:fmt"
import "core:log"
import "core:mem"
import "core:time"
import rl "vendor:raylib"

IS_MACOS_BUNDLE :: #config(MACOS_BUNDLE, false)

find_assets_root :: proc() -> (string, Error) {
when IS_MACOS_BUNDLE {
  bin_dir := filepath.dir(os.args[0])
  defer delete(bin_dir)

  parent_dir := filepath.dir(bin_dir)
  defer delete(parent_dir)

  result, err := filepath.join({parent_dir, "Resources", "assets"}, context.allocator)
  if err != nil {
    return "", memory_error(err)
  }
  return result, nil
} else {
  return "assets", nil
}
}

run :: proc() -> Error {
  assets_root := find_assets_root() or_return
  log.debugf("Assets root determined as %s", assets_root)

  game := Game {
    assets_root = assets_root,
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

main :: proc() {
  console_logger := log.create_console_logger()
  defer log.destroy_console_logger(console_logger)
  context.logger = console_logger

  exit_code := 0
  defer os.exit(exit_code)

  ta: mem.Tracking_Allocator
  mem.tracking_allocator_init(&ta, context.allocator)
  context.allocator = mem.tracking_allocator(&ta)

  clear_ta :: proc(ta: ^mem.Tracking_Allocator) {
    num_leaked, total_size: int
    for _, value in ta.allocation_map {
      num_leaked += 1
      total_size += value.size
      log.errorf("Leaked %v bytes at %v", value.size, value.location)
      leaked := true
    }

    if num_leaked > 0 {
      log.errorf("Found %v memory leaks for a total of %v bytes", num_leaked, total_size)
    }

    if len(ta.bad_free_array) > 0 {
      for v in ta.bad_free_array {
        log.errorf("Bad free at %v", v.location)
      }
    }

    mem.tracking_allocator_clear(ta)
    log.debugf("Tracking allocator cleared")
  }

  defer mem.tracking_allocator_destroy(&ta)
  defer clear_ta(&ta)

  err := run()
  if err != nil {
    log.fatalf("%s", error_string(err))
    exit_code = 1
  }
}
