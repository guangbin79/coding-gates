case: case-01-null-deref
volume: B
bugs:
  - id: b1
    file: src/user.ts
    line: 10
    expect: user.name 声明为 string|null 却未判空直接 .trim()，name 为 null 的用户传入 displayName/formatRoster 即抛 TypeError（触发输入：{id:1,name:null,email:null}）
clean: false
