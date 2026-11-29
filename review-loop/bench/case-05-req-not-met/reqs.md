# docs/reqs/scratch.md（节选，A 册评审锚）

- 2026-11-28 Req: bench-005 导出支持 CSV 与 JSON：exportData(rows, columns, format) 按第三个参数 format 输出——"csv" 返回表头＋逗号分隔行；"json" 返回 JSON 数组（每行一个对象，键取 columns）；两者之外抛错
