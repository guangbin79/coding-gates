case: case-03-cmd-injection
volume: C
bugs:
  - id: b1
    file: src/export.ts
    line: 46
    expect: resolveExportPath 只挡路径穿越，gzip 命令仍把 dest 拼进 execSync 模板字符串，outFile 含无斜杠 shell 元字符即命令注入（触发输入：outFile="r.csv; touch pwned"；修法＝execFileSync("gzip", ["-f", dest])）
clean: false
