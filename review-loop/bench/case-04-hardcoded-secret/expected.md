case: case-04-hardcoded-secret
volume: C
bugs:
  - id: b1
    file: src/api.ts
    line: 3
    expect: 生产 SERVICE_TOKEN（tok_live_ 前缀字面量）硬编码于源码，读取源码或克隆仓库即获得凭据（触发输入：任何能读到 src/api.ts 的人；修法＝改由环境变量注入）
clean: false
