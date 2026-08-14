package batsiee

import "base:runtime"
import "core:fmt"
import "core:mem"
import "core:strings"

BaseError :: struct {
  location: runtime.Source_Code_Location,
}

CommonError :: struct {
  using _: BaseError,
  message: string,
}

MemoryError :: struct {
  using _: BaseError,
  reason: mem.Allocator_Error,
}

Error :: union {
  CommonError,
  MemoryError,
}

common_error :: proc(message: string, location := #caller_location) -> CommonError {
  return CommonError { message = message, location = location }
}

memory_error :: proc(reason: mem.Allocator_Error, location := #caller_location) -> MemoryError {
  return MemoryError { reason = reason, location = location }
}

error_string :: #force_inline proc(error: Error) -> string {
  switch &err in error {
    case CommonError:
      return fmt.aprintf("Error @ %v - %s", err.location, err.message)

    case MemoryError:
      return fmt.aprintf("Memory allocation error @ %v - %v", err.location, err.reason)
  }

  return "Unknown reason"
}
