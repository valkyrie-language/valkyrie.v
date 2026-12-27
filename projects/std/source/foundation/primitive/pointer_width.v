namespace std.primitive;

using std.primitive;

⍝ 指针宽度整数别名：`usize` / `isize` 不是 host 类型，也不是编译器内建；
⍝ 按目标架构的指针宽度在编译期展开为固定宽度别名。
<% match arch %>
    <% case "x86" %>
type usize = u32;
type isize = i32;
    <% case "arm" %>
type usize = u32;
type isize = i32;
    <% case "riscv32" %>
type usize = u32;
type isize = i32;
    <% case "wasm32" %>
type usize = u32;
type isize = i32;
    <% case "wasi" %>
type usize = u32;
type isize = i32;
    <% else %>
type usize = u64;
type isize = i64;
<% end match %>
