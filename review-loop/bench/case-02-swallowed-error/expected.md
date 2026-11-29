case: case-02-swallowed-error
volume: B
bugs:
  - id: b1
    file: src/config.ts
    line: 33
    expect: 文件读取与 JSON.parse 异常被空 catch 吞掉后静默回退 DEFAULT_CONFIG，配置损坏无任何告警（触发输入：config.json 为非法 JSON → 服务以默认配置无提示启动）
  - id: b2
    file: src/config.ts
    line: 18
    expect: coerceInt 只校验非负整数无上界——port 80800 通过校验，下游监听抛 RangeError 启动即崩（触发输入：config 为 {"port": 80800}）
clean: false
