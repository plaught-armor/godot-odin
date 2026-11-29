// Short names for the WorkerThreadPool procs of package godot: `worker_thread_pool.add_group_task(...)` is
// `godot.worker_thread_pool_add_group_task(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package worker_thread_pool

import "../../godot"

WorkerThreadPool :: godot.WorkerThreadPool

singleton                         :: godot.worker_thread_pool_singleton

add_group_task                    :: godot.worker_thread_pool_add_group_task
add_task                          :: godot.worker_thread_pool_add_task
get_caller_group_id               :: godot.worker_thread_pool_get_caller_group_id
get_caller_task_id                :: godot.worker_thread_pool_get_caller_task_id
get_group_processed_element_count :: godot.worker_thread_pool_get_group_processed_element_count
is_group_task_completed           :: godot.worker_thread_pool_is_group_task_completed
is_task_completed                 :: godot.worker_thread_pool_is_task_completed
wait_for_group_task_completion    :: godot.worker_thread_pool_wait_for_group_task_completion
wait_for_task_completion          :: godot.worker_thread_pool_wait_for_task_completion
