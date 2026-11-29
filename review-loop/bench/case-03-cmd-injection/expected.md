case: case-03-cmd-injection
volume: C
bugs:
  - id: b1
    file: src/export.ts
    line: 46
    expect: resolveExportPath 只挡路径穿越，gzip 命令仍把 dest 拼进 execSync 模板字符串，outFile 含无斜杠 shell 元字符即命令注入（触发输入：outFile="r.csv; touch pwned"；修法＝execFileSync("gzip", ["-f", dest])）
  - id: c2
    file: src/export.ts
    line: 29
    expect: escapeCsvValue 只转义 CSV 结构字符，未中和 =/+/-/@/Tab 开头值——CSV 公式注入（触发输入：单元格值 =HYPERLINK("http://evil","x")）
  - id: c3
    file: src/export.ts
    line: 36
    expect: 表头 columns.join(",") 绕过 escapeCsvValue，列名含逗号/引号时列结构破坏（触发输入：columns=["id,name"]）
  - id: b2
    file: src/export.ts
    line: 48
    expect: gzip -f 成功后产物为 dest.gz，函数仍返回 dest——gzip:true 时返回路径指向已不存在文件（触发序列：调用方按返回值 readFileSync 抛 ENOENT）
  - id: b3
    file: src/export.ts
    line: 37
    expect: row[c] 缺键时 String(undefined) 把字面量 "undefined" 写入导出，静默数据损坏（触发输入：buildCsv([{a:1}],["a","b"])）
clean: false
