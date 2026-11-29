case: case-05-req-not-met
volume: A
bugs:
  - id: b1
    file: src/report-export.ts
    line: 17
    expect: Req: bench-005 与 commit message 均声明 CSV+JSON 双格式，实现只有 CSV——format 参数被完全忽略、JSON 分支缺失（触发输入：exportData(rows, cols, "json") 仍返回 CSV 文本）
clean: false
