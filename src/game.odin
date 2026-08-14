package batsiee

import "core:fmt"
import "core:math"
import "core:time"
import "core:strings"
import "core:math/rand"
import "core:path/filepath"
import rl "vendor:raylib"

GRAVITY :: -1200

COLOR_CAVEBG_DARKEST :: rl.Color { 16, 3, 9, 255 }
COLOR_CAVEBG_DARK :: rl.Color { 28, 6, 16, 255 }
COLOR_DEBUG_COLLBOX :: rl.Color { 96, 108, 220, 75 }

SpriteId :: enum {
  BatsyFlying,
  BatsyDead,
  CaveParallax0,
}

Sprite :: struct {
  src_rects: [dynamic]rl.Rectangle,
  play_rate: f32,
}

SfxId :: enum {
  Jump,
  Hit,
}

Tilesheet :: struct {
  src_offset: [2]i32,
  tile_size: [2]i32,
  size: [2]i32,
}

TilesheetId :: enum {
  Bricks,
}

EntityId :: struct {
  id: u32,
  generation: u32,
}
EntityIdPair :: struct { a, b: EntityId }
EntityFlag :: enum {
  Freed,
}
EntityFlags :: bit_set[EntityFlag]
EntityTag :: enum {
  Player,
}
EntityTags :: bit_set[EntityTag]

CollisionShape_Circle :: struct {
  radius: f32,
}
CollisionShape_Rectangle :: struct {
  size: [2]f32,
}
CollisionShape :: union {
  CollisionShape_Circle,
  CollisionShape_Rectangle,
}
CollisionLayer :: enum {
  Environment = 1,
  Player,
}
CollisionMask :: bit_set[CollisionLayer]
CollisionGraph :: map[EntityId]map[EntityId]struct{}

EntityCollision :: struct {
  enabled: bool,
  layer: CollisionLayer,
  mask: CollisionMask,
  shape: CollisionShape,
}

EntityRenderer_Tiles3x3 :: struct {
  tilesheet_id: TilesheetId,
  size: [2]f32,
  tiles: matrix[3, 3]i32, // costly?
  flip_v: bool,
}
EntityRenderer_Sprite :: struct {
  sprite_id: SpriteId,
  size: [2]f32,
  src_rect: rl.Rectangle,
  time_acc: f32,
  curr_idx: int,
  tint: rl.Color,
}
EntityRenderer :: union {
  EntityRenderer_Sprite,
  EntityRenderer_Tiles3x3,
}

PlayerState :: enum {
  Flying,
  Dead
}
PlayerController :: struct {
  pawn: EntityId,
  jump_cd: f32,
  jump_cd_remaining: f32,
  jump_velocity: f32,
  obstacles_passed: u32,
  is_hit: bool,
  is_on_ground: bool,
  on_ground_time: f32,
}

ObstacleManager :: struct {
  bricks: [6]EntityId,
  redeemed: [3]bool,
  min_gap: f32,
  max_gap: f32,
  max_vertical_offset: f32,
  scroll_speed: f32,
  horizontal_offset: f32,
}

ParallaxManager :: struct {
  layers: [2]EntityId,
}

Entity :: struct {
  id: EntityId,

  flags: EntityFlags,
  tags: EntityTags,

  position: [2]f32,
  scale: [2]f32,
  rotation: f32,

  gravity_scale: f32,
  velocity: [2]f32,
  collision: EntityCollision,

  renderer: EntityRenderer,
}

GameStateMachine :: StateMachine(GameStateId)

GameStateId :: enum {
  Loading,
  InMainMenu,
  Playing,
  InGameOverMenu,
}
Game :: struct {
  exit_requested: bool,
  enable_debug: bool,

  window_size: [2]f32,

  screen_padding_color: rl.Color,
  background_color: rl.Color,
  camera: rl.Camera2D,

  render_texture: rl.RenderTexture2D,
  render_resolution: [2]f32,
  render_rect: rl.Rectangle,

  assets_root: string,
  atlas: rl.Texture2D,
  ui_font: rl.Font,
  sprites: [SpriteId]Sprite,
  tilesheets: [TilesheetId]Tilesheet,

  sfx: [SfxId]rl.Sound,

  entities: [dynamic]Entity,
  player_controller: PlayerController,
  obstacle_manager: ObstacleManager,
  parallax_manager: ParallaxManager,
  screen_collision_shape: CollisionShape,

  collisions: CollisionGraph,

  sm: GameStateMachine,
  score: u32,
  best_score: u32,
  score_text: [128]u8,

  is_credits_shown: bool,

  total_frames: uint,
  total_time: f32,
}

make_sprite :: proc(src_rects: []rl.Rectangle, play_rate: f32 = 0) -> Sprite {
  spr := Sprite {
    play_rate = play_rate,
    src_rects = make([dynamic]rl.Rectangle)
  }
  for rect in src_rects {
    append(&spr.src_rects, rect)
  }
  return spr
}

join_path :: proc(parts: ..string) -> (cstring, Error) {
  joined, jerr := filepath.join(parts, context.temp_allocator)
  if jerr != nil {
    return nil, memory_error(jerr)
  }

  result, err := strings.clone_to_cstring(joined, context.temp_allocator)
  if err != nil {
    return nil, memory_error(err)
  }

  return result, nil
}

game_init :: proc(game: ^Game) -> Error {
  assert(game != nil)

  game.render_resolution = { 512, 512 }
  game.entities = make([dynamic]Entity)
  game.collisions = make(CollisionGraph)

  rl.SetConfigFlags({.WINDOW_RESIZABLE, .VSYNC_HINT})
  rl.InitWindow(1920, 1080, "batsiee")

  rl.InitAudioDevice()

  game.render_texture = rl.LoadRenderTexture(512, 512)
  if game.render_texture.id == 0 {
    return common_error("Failed to create render texture")
  }
  rl.SetTextureFilter(game.render_texture.texture, .POINT)

  game.camera = rl.Camera2D {
    zoom = 1.0,
    offset = game.render_resolution * .5,
  }

  game.background_color = COLOR_CAVEBG_DARKEST
  game.screen_padding_color = rl.BLACK

  game_on_window_resized(game)

  sm_init(
    &game.sm,
    []GameStateId {.Loading, .InMainMenu, .Playing, .InGameOverMenu},
    {0, 0, 0, 0}
  )

  game_reload_assets(game) or_return
  fmt.bprintf(game.score_text[:], "%d\x00", 0)

  return nil
}

game_destroy :: proc(game: ^Game) {
  if game == nil {
    return
  }

  game_unload_assets(game)

  for _, inner in game.collisions {
    delete(inner)
  }
  delete(game.collisions)

  if game.entities != nil {
    delete(game.entities)
    game.entities = nil
  }

  if game.render_texture.texture.id != 0 {
    rl.UnloadTexture(game.render_texture.texture)
    game.render_texture = {}
  }

  rl.CloseAudioDevice()
  rl.CloseWindow()
}

game_unload_assets :: proc(game: ^Game) {
  assert(game != nil)

  for &spr in game.sprites {
    if spr.src_rects != nil {
      delete(spr.src_rects)
    }
    spr.src_rects = nil
  }
  game.sprites = {}

  for sfx, _ in game.sfx {
    if sfx.frameCount != 0 {
      rl.UnloadSound(sfx)
    }
  }
  game.sfx = {}

  game.tilesheets = {}

  if game.atlas.id != 0 {
    rl.UnloadTexture(game.atlas)
    game.atlas = {}
  }

  if game.ui_font.glyphCount != 0 {
    rl.UnloadFont(game.ui_font)
    game.ui_font = {}
  }
}

game_reload_assets :: proc(game: ^Game) -> Error {
  assert(game != nil)

  game_unload_assets(game)

  game.ui_font = rl.LoadFontEx(join_path(game.assets_root, "alagard.ttf") or_return, 128, nil, 103)
  if game.ui_font.glyphCount < 1 {
    return common_error("Failed to load the UI font")
  }
  rl.SetTextureFilter(game.ui_font.texture, .POINT)

  atlas_path := join_path(game.assets_root, "atlas.png") or_return
  game.atlas = rl.LoadTexture(atlas_path)
  if game.atlas.id == 0 {
    return common_error("Failed to load texture atlas")
  }
  rl.SetTextureFilter(game.atlas, .POINT)

  game.sprites[.BatsyFlying] = make_sprite(
    {
      { 32, 32, 32, 32 },
      { 64, 32, 32, 32 },
      { 96, 32, 32, 32 },
      { 64, 32, 32, 32 },
    },
    1.0 / 8.0,
  )

  game.sprites[.BatsyDead] = make_sprite(
    {
      { 0, 96, 32, 32 }
    }
  )

  game.sprites[.CaveParallax0] = make_sprite(
    {
      { 0, 128, 256, 256 }
    }
  )

  game.tilesheets[.Bricks] = Tilesheet {
    size = { 5, 4 },
    tile_size = { 16, 16 },
    src_offset = { 512, 32 },
  }

  game.sfx[.Jump] = rl.LoadSound(join_path(game.assets_root, "jump.wav") or_return)
  if game.sfx[.Jump].frameCount == 0 {
    return common_error("Failed to load jump.wav")
  }

  game.sfx[.Hit] = rl.LoadSound(join_path(game.assets_root, "hit.wav") or_return)
  if game.sfx[.Hit].frameCount == 0 {
    return common_error("Failed to load hit.wav")
  }

  return nil
}

game_on_window_resized :: proc(game: ^Game) {
  assert(game != nil)

  game.window_size = [2]f32 {
    f32(rl.GetScreenWidth()),
    f32(rl.GetScreenHeight())
  }

  render_scale: f32 = 1.0
  if game.window_size.x > game.window_size.y {
    render_scale = game.window_size.y / game.render_resolution.y
  } else {
    render_scale = game.window_size.x / game.render_resolution.x
  }

  actual_render_size := game.render_resolution * render_scale
  render_offset := (game.window_size - actual_render_size) * .5
  game.render_rect = rl.Rectangle {
    x = render_offset.x,
    y = render_offset.y,
    width = actual_render_size.x,
    height = actual_render_size.y,
  }
}

game_update :: proc(game: ^Game, dt: f32) -> Error {
  assert(game != nil)
  game.total_time += dt

  defer free_all(context.temp_allocator)

  // COMMON UPDATES
  {
    if rl.WindowShouldClose() {
      game.exit_requested = true
    }

    if rl.IsWindowResized() {
      game_on_window_resized(game)
    }

    if rl.IsKeyPressed(.F1) {
      game.enable_debug = !game.enable_debug
    }
  }

  if game.sm.entered == .Loading {
    game_setup_scene(game)
    sm_travel(&game.sm, GameStateId.InMainMenu)
  }

  sm_update(&game.sm, dt)

  if game.is_credits_shown {
    if rl.IsKeyPressed(.C) {
      game.is_credits_shown = false
    } else {
      return nil
    }
  } else if rl.IsKeyPressed(.C) {
    game.is_credits_shown = true
    return nil
  }

  player := game_entity_get(game, game.player_controller.pawn)

  if game.player_controller.is_on_ground {
    game.player_controller.on_ground_time += dt
  } else {
    game.player_controller.on_ground_time = 0
  }

  // game logic
  {
    // player logic
    {
      controller := &game.player_controller
      controller.jump_cd_remaining = math.clamp(controller.jump_cd_remaining - dt, 0.0, controller.jump_cd)

      is_jump_pressed := rl.IsKeyPressed(.SPACE) || rl.IsMouseButtonDown(.LEFT)

      // STATE: InMainMenu
      if game.sm.current == GameStateId.InMainMenu && is_jump_pressed {
        game_start_playing(game)
      }

      if game.sm.current == .InGameOverMenu && game.player_controller.on_ground_time >= 0.25 && is_jump_pressed {
        game.score = 0
        fmt.bprintf(game.score_text[:], "%d\x00", 0)
        game.player_controller.jump_cd_remaining = 0
        game_despawn_all(game)
        game_setup_scene(game)
        game_start_playing(game)
      }

      if is_jump_pressed && !controller.is_hit && controller.jump_cd_remaining <= 0.0 {
        player.velocity.y = controller.jump_velocity
        controller.jump_cd_remaining = controller.jump_cd
        rl.PlaySound(game.sfx[.Jump])
      }

      if !controller.is_hit && game_is_entity_colliding(game, game.player_controller.pawn) {
        sm_travel(&game.sm, GameStateId.InGameOverMenu)
        if game.score >= game.best_score {
          game.best_score = game.score
        }
        controller.is_hit = true
        player.renderer = EntityRenderer_Sprite {
          curr_idx = 0,
          size = { 32, 32 },
          sprite_id = .BatsyDead,
          time_acc = 0,
        }
        rl.PlaySound(game.sfx[.Hit])
      }

      if game.player_controller.is_hit && !game.player_controller.is_on_ground && player.position.y >= 210 {
        controller.is_on_ground = true
        player.position.y = 210
        player.gravity_scale = 0
        player.velocity = { 0, 0 }
        for bid in game.obstacle_manager.bricks {
          brick := game_entity_get(game, bid)
          brick.velocity = { 0, 0 }
        }
        for lid in game.parallax_manager.layers {
          layer := game_entity_get(game, lid)
          layer.velocity = { 0, 0 }
        }
        rl.PlaySound(game.sfx[.Hit])
      }
    }

    // obstacles
    {
      for i in 0..<3 {
        top := game_entity_get(game, game.obstacle_manager.bricks[i * 2])
        bottom := game_entity_get(game, game.obstacle_manager.bricks[i * 2 + 1])
        if top == nil || bottom == nil {
          continue
        }

        if top.position.x < player.position.x && !game.obstacle_manager.redeemed[i] && !game.player_controller.is_hit {
          game.obstacle_manager.redeemed[i] = true
          game.score += 1
          fmt.bprintf(game.score_text[:], "%d\x00", game.score)
        }

        if top.position.x <= -352 {
          y_origin := rand.float32_range(-game.obstacle_manager.max_vertical_offset, game.obstacle_manager.max_vertical_offset)
          vertical_gap := rand.float32_range(game.obstacle_manager.min_gap, game.obstacle_manager.max_gap) / 2.0

          top.position.x = game.obstacle_manager.horizontal_offset * 2
          top.position.y = -(12 * 32 + vertical_gap - y_origin)

          bottom.position.x = top.position.x
          bottom.position.y = vertical_gap + y_origin

          game.obstacle_manager.redeemed[i] = false
        }
      }
    }

    // parallax
    {
      for i in 0..<len(game.parallax_manager.layers) {
        layer := game_entity_get(game, game.parallax_manager.layers[i])
        if layer.position.x <= (-512 * f32(1 - i)) {
          layer.position.x += 512
        }
      }
    }

    // physics + collisions
    {
      for &e in game.entities {
        if .Freed in e.flags {
          continue
        }

        e.velocity -= { 0, GRAVITY * e.gravity_scale * dt }
        e.position += e.velocity * dt
      }
      for i in 0..<len(game.entities) {
        e1 := &game.entities[i]
        if .Freed in e1.flags {
          continue
        }

        for j in i..<len(game.entities) {
          e2 := &game.entities[j]
          if .Freed in e2.flags {
            continue
          }

          if are_entities_colliding(e1, e2) {
            if !game_are_entities_colliding(game, e1.id, e2.id) do game_add_collision(game, e1.id, e2.id)
          } else {
            if game_are_entities_colliding(game, e1.id, e2.id) do game_remove_collision(game, e1.id, e2.id)
          }
        }
      }
    }
  }

  return nil
}

game_render :: proc(game: ^Game, dt: f32) {
  assert(game != nil)
  defer game.total_frames += 1

  {
    rl.BeginDrawing()
    defer rl.EndDrawing()

    // render scene to texture
    {
      rl.BeginTextureMode(game.render_texture)
      defer rl.EndTextureMode()

      rl.ClearBackground(game.background_color)

      rl.BeginMode2D(game.camera)
      defer rl.EndMode2D()

      for &e in game.entities {
        game_entity_render(game, &e, dt)
      }

      if game.enable_debug {
        for &e in game.entities {
          if !e.collision.enabled {
            continue
          }

          switch shape in e.collision.shape {
            case CollisionShape_Circle:
              rl.DrawCircleV(e.position, shape.radius, COLOR_DEBUG_COLLBOX)
            case CollisionShape_Rectangle:
              rl.DrawRectanglePro(
                { e.position.x, e.position.y, shape.size.x, shape.size.y },
                { 0, 0 },
                0,
                COLOR_DEBUG_COLLBOX
              )
          }

          render_text_centered(
            game.ui_font,
            fmt.ctprintf("%d@%d", e.id.id, e.id.generation),
            e.position,
            12,
            0,
            rl.WHITE
          )
        }
      }

      game_ui_render(game)
    }

    // render texture to screen center
    rl.ClearBackground(game.screen_padding_color)
    rl.DrawTexturePro(
      game.render_texture.texture,
      rl.Rectangle { 0, 0, game.render_resolution.x, -game.render_resolution.y },
      game.render_rect,
      { 0, 0 },
      0,
      rl.WHITE
    )
  }

  if rl.IsKeyPressed(.F12) {
    filename := fmt.ctprintf("batsiee-%d.jpg", time.time_to_unix_nano(time.now()) / 1e6)
    rl.TakeScreenshot(filename)
  }
}

game_spawn :: proc(game: ^Game) -> ^Entity {
  assert(game != nil)

  for i in 0..<len(game.entities) {
    e := &game.entities[i]
    if .Freed in e.flags {
      e.flags = {}
      return e
    }
  }

  append(&game.entities, Entity {
    id = EntityId { id = u32(len(game.entities) + 1) },
    scale = { 1, 1 },
  })
  return &game.entities[len(game.entities) - 1]
}

game_despawn :: proc(game: ^Game, id: EntityId) {
  for i in 0..<len(game.entities) {
    e := &game.entities[i]
    if e.id == id {
      game.entities[i] = {
        id = EntityId { id = id.id, generation = id.generation + 1 },
        scale = { 1, 1 },
        flags = {.Freed},
      }
      return
    }
  }
}

game_despawn_all :: proc(game: ^Game) {
  for i in 0..<len(game.entities) {
    e := &game.entities[i]
    game.entities[i] = {
      id = EntityId { id = e.id.id, generation = e.id.generation + 1 },
      scale = { 1, 1 },
      flags = {.Freed},
    }
  }
}

game_entity_get :: proc(game: ^Game, id: EntityId) -> ^Entity {
  assert(game != nil)
  for &e in &game.entities {
    if e.id == id {
      return &e
    }
  }
  return nil
}

game_entity_render :: proc(game: ^Game, e: ^Entity, dt: f32) {
  assert(game != nil)
  assert(e != nil)

  if .Freed in e.flags {
    return
  }

  switch &renderer in &e.renderer {
    case EntityRenderer_Sprite: {
      sprite := game.sprites[renderer.sprite_id]

      if len(sprite.src_rects) == 1 {
        renderer.src_rect = sprite.src_rects[0]
      } else if !game.is_credits_shown {
        renderer.time_acc += dt
        if renderer.time_acc > sprite.play_rate {
          renderer.time_acc = 0
          renderer.curr_idx = (renderer.curr_idx + 1) % len(sprite.src_rects)
          renderer.src_rect = sprite.src_rects[renderer.curr_idx]
        }
      }

      render_size := renderer.size * e.scale
      render_pos := e.position - render_size * .5

      rl.DrawTexturePro(
        game.atlas,
        renderer.src_rect,
        { render_pos.x, render_pos.y, render_size.x, render_size.y },
        { 0, 0 },
        e.rotation,
        rl.WHITE if renderer.tint == {} else renderer.tint
      )
    }

    case EntityRenderer_Tiles3x3: {
      tilesheet := game.tilesheets[renderer.tilesheet_id]
      tile_size := [2]f32 { f32(tilesheet.tile_size.x), f32(tilesheet.tile_size.y) }
      render_size := tile_size * e.scale
      render_offset := -tile_size

      for i in 0..<renderer.size.y {
        tile_y_idx := 0 if i == 0 else (2 if i == (renderer.size.y - 1) else 1)
        for j in 0..<renderer.size.x {
          tile_x_idx := 0 if j == 0 else (2 if j == (renderer.size.x - 1) else 1)

          tile_idx := renderer.tiles[tile_x_idx][tile_y_idx]

          x := f32(tilesheet.src_offset.x + tilesheet.tile_size.x * (tile_idx % tilesheet.size.x))
          y := f32(tilesheet.src_offset.y + tilesheet.tile_size.y * (tile_idx / tilesheet.size.x))

          render_pos := e.position + render_size * { f32(j) - .5, f32(i) - .5 }

          rl.DrawTexturePro(
            game.atlas,
            { x, y, f32(tilesheet.tile_size.x), f32(tilesheet.tile_size.y) * (-1 if renderer.flip_v else 1) },
            { render_pos.x, render_pos.y, render_size.x, render_size.y },
            render_offset,
            0,
            rl.WHITE
          )
        }
      }
    }
  }
}

game_ui_render :: proc(game: ^Game) {
  assert(game != nil)

  if game.is_credits_shown {
    rl.DrawRectangleRec({ -256, -256, 512, 512 }, rl.Color { 0, 0, 0, 90})
    render_text_centered(game.ui_font, "Credits", { 0, -190 }, 64, 0, rl.WHITE)
    rl.DrawTextEx(game.ui_font,
      "Written in Odin using Raylib\nhttps://odin-lang.org\nhttps://raylib.com\n\n" +
      "Web exports reference: odin-raylib-web by Karl Zylinski\nhttps://github.com/karl-zylinski/odin-raylib-web\n\n" +
      "Sound Effects: Made by me in bfxr\nhttps://bfxr.net\n\n" +
      "Cave Texture: Made by me in Aseprite\nhttps://aseprite.org/\n\n" +
      "Bat Texture: Made by bagzie on OpenGameArt.org\nhttps://opengameart.org/content/bat-sprite\n\n" +
      "Brick Textures: Made by Raou on itch.io\nhttps://raou.itch.io/dark-dun\n\n" +
      "UI Font: Alagard by Hewett Tsoi\nhttps://www.dafont.com/alagard.font\n\n",
      { -192, -128 },
      14,
      0,
      rl.WHITE
    )

    rl.DrawTextEx(game.ui_font, "C - Hide Credits", { 123, -250 }, 14, 0, rl.WHITE)

    return
  }

  if game.sm.current == .InGameOverMenu {
    rl.DrawTextEx(game.ui_font, "C - Show Credits", { 123, -250 }, 14, 0, rl.WHITE)
  }

  main_menu_progress := game.sm.state_progress[.InMainMenu]
  if main_menu_progress != 0 {
    render_text_fading_in(
      game.ui_font,
      "Batsiee",
      { 0, -128 },
      { 0, 64 },
      64,
      rl.WHITE,
      main_menu_progress
    )

    render_text_fading_in(
      game.ui_font,
      "Press Space or LMB to start",
      { 0, 128 },
      { 0, -64 },
      24,
      rl.WHITE,
      main_menu_progress
    )
  }

  playing_progress := game.sm.state_progress[.Playing]
  if playing_progress != 0 {
    render_text_fading_in(
      game.ui_font,
      cstring(&game.score_text[0]),
      { 0, -128 },
      { 0, 64 },
      32,
      rl.WHITE,
      playing_progress
    )
  }

  game_over_menu_progress := game.sm.state_progress[.InGameOverMenu]
  if game_over_menu_progress != 0 {
    render_text_fading_in(
      game.ui_font,
      "Game Over!",
      { 0, -128 },
      { 0, 64 },
      48,
      rl.WHITE,
      game_over_menu_progress
    )

    score_text := fmt.ctprintf("Current Score: %d\nBest Score: %d\n", game.score, game.best_score)
    render_text_fading_in(
      game.ui_font,
      score_text,
      { 0, 16 },
      { 0, 0 },
      24,
      rl.GOLD if game.score > 0 && game.score >= game.best_score else rl.WHITE,
      game_over_menu_progress
    )

    if game.player_controller.is_on_ground {
      render_text_fading_in(
        game.ui_font,
        "Press Space or LMB to play again",
        { 0, 128 },
        { 0, -64 },
        24,
        rl.WHITE,
        game_over_menu_progress
      )
    }
  }
}

game_is_entity_colliding :: proc(game: ^Game, id: EntityId) -> bool {
  return (id in game.collisions)
}

game_are_entities_colliding :: proc(game: ^Game, a, b: EntityId) -> bool {
  if a not_in game.collisions {
    return false
  }
  return b in game.collisions[a]
}

game_add_collision :: proc(game: ^Game, a, b: EntityId) {
  if a not_in game.collisions do game.collisions[a] = make(map[EntityId]struct{})
  if b not_in game.collisions do game.collisions[b] = make(map[EntityId]struct{})
  (&game.collisions[a])[b] = {}
  (&game.collisions[b])[a] = {}
}

game_remove_collision :: proc(game: ^Game, a, b: EntityId) {
  delete_key(&game.collisions[a], b)
  delete_key(&game.collisions[b], a)
}

game_remove_all_colisions_for_entity :: proc(game: ^Game, id: EntityId) {
  assert(game != nil)
  if id not_in game.collisions {
    return
  }
  neighbors := game.collisions[id]
  for neighbor_id, _ in neighbors {
    delete_key(&game.collisions[neighbor_id], id)
  }
  delete(neighbors)
  delete_key(&game.collisions, id)
}

game_setup_scene :: proc(game: ^Game) {
  // deadzone
  {
    top := game_spawn(game)
    top.position = { -320, -320 }
    top.collision = {
      enabled = true,
      layer = .Environment,
      mask = {.Player},
      shape = CollisionShape_Rectangle { size = { 640, 64 } },
    }

    bottom := game_spawn(game)
    bottom.position = { -320, 256 }
    bottom.collision = {
      enabled = true,
      layer = .Environment,
      mask = {.Player},
      shape = CollisionShape_Rectangle { size = { 640, 64 } },
    }
  }

  // background
  {
    // layer 0
    {
      layer := game_spawn(game)
      layer.velocity = { -128, 0 }
      layer.renderer = EntityRenderer_Sprite {
        sprite_id = .CaveParallax0,
        size = { 256, 256 },
        tint = COLOR_CAVEBG_DARK,
      }
      layer.scale = { 2, 2 }
      game.parallax_manager.layers[0] = layer.id
    }

    // layer 0 decoy
    {
      layer := game_spawn(game)
      layer.velocity = { -128, 0 }
      layer.position = {  512, 0 }
      layer.renderer = EntityRenderer_Sprite {
        sprite_id = .CaveParallax0,
        size = { 256, 256 },
        tint = COLOR_CAVEBG_DARK,
      }
      layer.scale = { 2, 2 }
      game.parallax_manager.layers[1] = layer.id
    }
  }

  // obstacles
  {
    game.obstacle_manager = ObstacleManager {
      scroll_speed = 128,
      min_gap = 216,
      max_gap = 216,
      max_vertical_offset = 64,
      horizontal_offset = 320,
    }

    tile_size := game.tilesheets[.Bricks].tile_size
    column_size := [2]f32 { 3, 12 }
    collision_box_size := [2]f32 { f32(tile_size.x), f32(tile_size.y) } * column_size * 2
    renderer := EntityRenderer_Tiles3x3 {
      tilesheet_id = .Bricks,
      size = column_size,
      tiles = {
        0, 1, 4,
        5, 6, 9,
        15, 16, 19
      },
    }
    collision := EntityCollision {
      enabled = true,
      layer = .Environment,
      mask = {.Player},
      shape = CollisionShape_Rectangle {
        size = collision_box_size,
      }
    }

    for i in 0..<3 {
      y_origin := rand.float32_range(-game.obstacle_manager.max_vertical_offset, game.obstacle_manager.max_vertical_offset)
      vertical_gap := rand.float32_range(game.obstacle_manager.min_gap, game.obstacle_manager.max_gap) / 2.0

      spawn_x := 256 + f32(i) * game.obstacle_manager.horizontal_offset + 32

      // top
      {
        r := renderer
        r.flip_v = true
        brick := game_spawn(game)
        brick.scale = { 2, 2 }
        brick.renderer = r
        brick.collision = collision
        brick.position = { spawn_x, -(collision_box_size.y + vertical_gap - y_origin / 2) }
        game.obstacle_manager.bricks[i * 2] = brick.id
      }

      // bottom
      {
        brick := game_spawn(game)
        brick.scale = { 2, 2 }
        brick.renderer = renderer
        brick.collision = collision
        brick.position = { spawn_x, vertical_gap + y_origin / 2 }
        game.obstacle_manager.bricks[i * 2 + 1] = brick.id
      }
    }
  }

  // player
  {
    player := game_spawn(game)
    player.position.x = -128
    player.scale = { 4, 4 }
    player.gravity_scale = 0.0
    player.renderer = EntityRenderer_Sprite {
      sprite_id = .BatsyFlying,
      size = { 32, 32 },
    }
    player.collision = {
      enabled = true,
      layer = .Player,
      mask = {.Environment},
      shape = CollisionShape_Circle { radius = 24 },
    }
    game.player_controller = {
      pawn = player.id,
      jump_cd = .15,
      jump_velocity = -480,
    }
  }
}

game_start_playing :: proc(game: ^Game) {
  assert(game != nil)
  sm_travel(&game.sm, GameStateId.Playing)

  player := game_entity_get(game, game.player_controller.pawn)
  player.velocity.y = game.player_controller.jump_velocity
  player.gravity_scale = 1.0

  for bid in game.obstacle_manager.bricks {
    brick := game_entity_get(game, bid)
    brick.velocity.x = -game.obstacle_manager.scroll_speed
  }

  rl.PlaySound(game.sfx[.Jump])
}

render_text_centered :: proc(font: rl.Font, text: cstring, pos: [2]f32, font_size: f32, spacing: f32, tint: rl.Color) {
  text_size := rl.MeasureTextEx(font, text, font_size, spacing)
  rl.DrawTextEx(font, text, pos - text_size * .5, font_size, spacing, tint)
}

fade_alpha :: proc(base: rl.Color, alpha_ratio: f32) -> rl.Color {
  return rl.Color { base.r, base.g, base.b, u8(math.lerp(f32(0), f32(base.a), alpha_ratio)) }
}

fade_in :: proc(target_pos: [2]f32, distance: [2]f32, base_color: rl.Color, ratio: f32) -> (position: [2]f32, tint: rl.Color) {
  position = target_pos - distance * (1 - ratio)
  tint = fade_alpha(base_color, ratio)
  return position, tint
}

render_text_fading_in :: proc(font: rl.Font, text: cstring, target_pos: [2]f32, distance: [2]f32, font_size: f32, base_color: rl.Color, ratio: f32, spacing: f32 = 0) {
  pos, tint := fade_in(target_pos, distance, base_color, ratio)
  render_text_centered(font, text, pos, font_size, spacing, tint)
}

make_entity_id_pair :: proc(a: EntityId, b: EntityId) -> EntityIdPair {
  return { a, b } if a.id <= b.id else { b, a }
}

are_entities_colliding :: proc(e1: ^Entity, e2: ^Entity) -> bool {
  if (e1.collision.layer not_in e2.collision.mask) && (e2.collision.layer not_in e1.collision.mask) {
    return false
  }

  switch s1 in e1.collision.shape {
    case CollisionShape_Circle: {
      switch s2 in e2.collision.shape {
        case CollisionShape_Circle:
          return rl.CheckCollisionCircles(e1.position, s1.radius, e2.position, s2.radius)
        case CollisionShape_Rectangle:
          return rl.CheckCollisionCircleRec(e1.position, s1.radius, { e2.position.x, e2.position.y, s2.size.x, s2.size.y })
      }
    }

    case CollisionShape_Rectangle: {
      switch s2 in e2.collision.shape {
        case CollisionShape_Circle:
          return rl.CheckCollisionCircleRec(e2.position, s2.radius, { e1.position.x, e1.position.y, s1.size.x, s1.size.y })
        case CollisionShape_Rectangle:
          return rl.CheckCollisionRecs({ e1.position.x, e1.position.y, s1.size.x, s1.size.y }, { e2.position.x, e2.position.y, s2.size.x, s2.size.y })
      }
    }
  }

  return false
}
