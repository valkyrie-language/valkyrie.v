namespace std.adaptor.clr.threading;

[opaque]
structure TaskHandle { }

[opaque]
structure ActionHandle { }

[clr("System.Runtime", "System.Threading.Tasks.Task", "Run")]
micro task_run(action: ActionHandle): TaskHandle

[clr("System.Runtime", "System.Threading.Tasks.Task", "Delay")]
micro task_delay(milliseconds: i32): TaskHandle

[clr("System.Runtime", "System.Threading.Tasks.Task", "WaitAll")]
micro task_wait_all(tasks: [TaskHandle]): unit

[clr("System.Runtime", "System.Threading.Thread", "Sleep")]
micro thread_sleep(milliseconds: i32): unit

