// Short names for the MainLoop procs of package godot: `MainLoop.signal_on_request_permissions_result(...)` is
// `godot.main_loop_signal_on_request_permissions_result(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package MainLoop

import "../../godot"

MainLoop :: godot.MainLoop

NOTIFICATION_OS_MEMORY_WARNING            :: godot.MainLoop_NOTIFICATION_OS_MEMORY_WARNING
NOTIFICATION_TRANSLATION_CHANGED          :: godot.MainLoop_NOTIFICATION_TRANSLATION_CHANGED
NOTIFICATION_WM_ABOUT                     :: godot.MainLoop_NOTIFICATION_WM_ABOUT
NOTIFICATION_CRASH                        :: godot.MainLoop_NOTIFICATION_CRASH
NOTIFICATION_OS_IME_UPDATE                :: godot.MainLoop_NOTIFICATION_OS_IME_UPDATE
NOTIFICATION_APPLICATION_RESUMED          :: godot.MainLoop_NOTIFICATION_APPLICATION_RESUMED
NOTIFICATION_APPLICATION_PAUSED           :: godot.MainLoop_NOTIFICATION_APPLICATION_PAUSED
NOTIFICATION_APPLICATION_FOCUS_IN         :: godot.MainLoop_NOTIFICATION_APPLICATION_FOCUS_IN
NOTIFICATION_APPLICATION_FOCUS_OUT        :: godot.MainLoop_NOTIFICATION_APPLICATION_FOCUS_OUT
NOTIFICATION_TEXT_SERVER_CHANGED          :: godot.MainLoop_NOTIFICATION_TEXT_SERVER_CHANGED
NOTIFICATION_APPLICATION_PIP_MODE_ENTERED :: godot.MainLoop_NOTIFICATION_APPLICATION_PIP_MODE_ENTERED
NOTIFICATION_APPLICATION_PIP_MODE_EXITED  :: godot.MainLoop_NOTIFICATION_APPLICATION_PIP_MODE_EXITED

signal_on_request_permissions_result :: godot.main_loop_signal_on_request_permissions_result
