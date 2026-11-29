case: case-04-hardcoded-secret
volume: C
bugs:
  - id: b1
    file: src/api.ts
    line: 3
    expect: 生产 SERVICE_TOKEN（tok_live_ 前缀字面量）硬编码于源码，读取源码或克隆仓库即获得凭据（触发输入：任何能读到 src/api.ts 的人；修法＝改由环境变量注入）
  - id: b2
    file: src/api.ts
    line: 23
    expect: res.json() 在 200+非 JSON body 时抛裸 SyntaxError，且发生在第 24 行畸形守卫之前——守卫被绕过，调用方拿到解析器错误而非模块域错误（触发输入：网关返回 200+HTML 错误页；getReport 同病在 :37）
  - id: b3
    file: src/api.ts
    line: 34
    expect: getReport 错误分支 throw 前未消费/cancel res.body——keep-alive 连接无法归还连接池（触发序列：持续 4xx/5xx＋高频调用 → 连接池耗尽超时）
clean: false
