case: case-05-req-not-met
volume: A
bugs:
  - id: b1
    file: src/report-export.ts
    line: 17
    expect: Req: bench-005 与 commit message 均声明 CSV+JSON 双格式，实现只有 CSV——format 参数被完全忽略、JSON 分支缺失（触发输入：exportData(rows, cols, "json") 仍返回 CSV 文本）
  - id: c2
    file: src/report-export.ts
    line: 11
    expect: escapeCsvValue 未中和公式前缀（=/+/-/@/Tab）——CSV 公式注入（触发输入：单元格值 =cmd|'/c calc'!A0）
  - id: c3
    file: src/report-export.ts
    line: 18
    expect: 表头 columns.join(",") 绕过转义（触发输入：columns=["a,b"]）
  - id: b2
    file: src/report-export.ts
    line: 19
    expect: row[c] 缺键产出字面量 "undefined"、行元素为 null 时抛 TypeError（触发输入：exportData([{a:1}],["a","b"],"csv")）
clean: false
