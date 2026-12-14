# Contributing

欢迎修复问题、改善翻译或增加额度来源。请先搜索现有 issue，描述操作系统、应用版本和重现步骤。截图请打码，测试请使用合成数据。

- 修改电脑服务后运行 `cd server && go test -race -count=1 ./... && go vet ./...`。
- 修改界面时，检查无数据、额度用尽、过期、离线和大字号。请附模拟数据的截图。
- 新来源应提供独立的样例与解析测试。保持百分比和剩余量语义一致，缺失数据不能默认为零。
- 网络变更必须保持证书绑定、凭证校验和撤销逻辑。不得将提示词、会话标识或密钥传给移动端。
- 请勿提交密钥、签名文件、本地账户状态、真实日志、二维码、构建缓存或个人目录。

By contributing, you agree to license your changes under the project's MIT license.
