# 参与贡献 Berth（泊斯终端）

欢迎为 Berth 提交 Issue、功能建议或 Pull Request！

## 本地开发流程

1. Fork 本仓库并创建功能分支（不要直接在 `main` 上提交）。
2. 确保本地测试与构建全部通过：

```bash
swift build
swift test
```

3. 涉及界面或图标调整时，请打包并启动实机查看布局效果：

```bash
./scripts/build-app.sh debug
open dist/Berth.app
```

4. 提交 PR 时请附带简要改动说明与测试结果。
