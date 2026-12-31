import Foundation

/// 内置高频运维命令规格库（离线可用、不侵入远端服务器）。
public struct CommandSubSpec: Sendable, Hashable {
    public var token: String
    public var summary: String
    public var insertsSpace: Bool

    public init(_ token: String, _ summary: String, insertsSpace: Bool = true) {
        self.token = token
        self.summary = summary
        self.insertsSpace = insertsSpace
    }
}

public struct CommandRootSpec: Sendable, Hashable {
    public var command: String
    public var summary: String
    public var subcommands: [CommandSubSpec]

    public init(_ command: String, _ summary: String, _ subcommands: [CommandSubSpec]) {
        self.command = command
        self.summary = summary
        self.subcommands = subcommands
    }
}

public enum CommandSpecCatalog {
    public static let roots: [CommandRootSpec] = [
        CommandRootSpec("docker", "容器引擎 CLI", [
            CommandSubSpec("ps", "查看运行中容器"),
            CommandSubSpec("ps -a", "查看全部容器", insertsSpace: false),
            CommandSubSpec("logs -f --tail 100", "持续追踪容器日志"),
            CommandSubSpec("exec -it", "进入容器交互终端"),
            CommandSubSpec("compose up -d", "后台启动编排服务", insertsSpace: false),
            CommandSubSpec("compose logs -f", "追踪编排日志"),
            CommandSubSpec("compose restart", "重启编排服务"),
            CommandSubSpec("images", "列出本地镜像", insertsSpace: false),
            CommandSubSpec("stats --no-stream", "容器资源快照", insertsSpace: false),
            CommandSubSpec("system df", "查看镜像与卷占用", insertsSpace: false),
        ]),
        CommandRootSpec("kubectl", "Kubernetes 集群控制", [
            CommandSubSpec("get pods -A", "列出全命名空间 Pod", insertsSpace: false),
            CommandSubSpec("get svc -A", "列出全部 Service", insertsSpace: false),
            CommandSubSpec("get nodes -o wide", "查看节点详情", insertsSpace: false),
            CommandSubSpec("logs -f", "持续跟踪 Pod 日志"),
            CommandSubSpec("describe pod", "查看 Pod 事件与详情"),
            CommandSubSpec("exec -it", "进入 Pod 容器"),
            CommandSubSpec("top pods", "查看 Pod CPU/内存", insertsSpace: false),
            CommandSubSpec("rollout restart deployment/", "滚动重启 Deployment", insertsSpace: false),
            CommandSubSpec("config get-contexts", "查看集群上下文", insertsSpace: false),
        ]),
        CommandRootSpec("systemctl", "Systemd 服务管理", [
            CommandSubSpec("status", "查看服务运行状态"),
            CommandSubSpec("restart", "重启服务"),
            CommandSubSpec("reload", "热重载服务配置"),
            CommandSubSpec("start", "启动服务"),
            CommandSubSpec("stop", "停止服务"),
            CommandSubSpec("enable --now", "启用并立即启动"),
            CommandSubSpec("list-units --type=service --state=failed", "查看失败服务", insertsSpace: false),
            CommandSubSpec("daemon-reload", "重载 unit 配置", insertsSpace: false),
        ]),
        CommandRootSpec("journalctl", "Systemd 日志查询", [
            CommandSubSpec("-u", "按服务 unit 过滤"),
            CommandSubSpec("-f -n 100", "实时跟踪最新 100 行"),
            CommandSubSpec("-xe", "跳转末尾并附带解释", insertsSpace: false),
            CommandSubSpec("--since \"1 hour ago\"", "最近 1 小时日志", insertsSpace: false),
            CommandSubSpec("-p err", "仅看错误级别日志", insertsSpace: false),
        ]),
        CommandRootSpec("git", "Git 版本控制", [
            CommandSubSpec("status -sb", "精简状态总览", insertsSpace: false),
            CommandSubSpec("log --oneline -n 20", "最近 20 条提交", insertsSpace: false),
            CommandSubSpec("pull --rebase", "变基拉取远端更新", insertsSpace: false),
            CommandSubSpec("diff --stat", "查看改动统计", insertsSpace: false),
            CommandSubSpec("switch", "切换分支"),
            CommandSubSpec("worktree list", "查看工作树列表", insertsSpace: false),
        ]),
        CommandRootSpec("tmux", "持久会话复用器", [
            CommandSubSpec("ls", "列出会话", insertsSpace: false),
            CommandSubSpec("attach -t", "附着指定会话"),
            CommandSubSpec("new -s", "创建命名会话"),
            CommandSubSpec("kill-session -t", "结束指定会话"),
        ]),
        CommandRootSpec("nginx", "Nginx Web 服务器", [
            CommandSubSpec("-t", "校验配置文件语法", insertsSpace: false),
            CommandSubSpec("-T", "输出完整合并配置", insertsSpace: false),
            CommandSubSpec("-s reload", "平滑重载配置", insertsSpace: false),
        ]),
        CommandRootSpec("ss", "现代 Socket 统计", [
            CommandSubSpec("-tulpn", "查看全部监听端口及进程", insertsSpace: false),
            CommandSubSpec("-s", "连接汇总统计", insertsSpace: false),
            CommandSubSpec("-antp", "查看 TCP 连接与进程", insertsSpace: false),
        ]),
        CommandRootSpec("rsync", "增量文件同步", [
            CommandSubSpec("-avz --progress", "归档压缩并显示进度"),
            CommandSubSpec("-avz --delete", "镜像同步（含删除）"),
        ]),
        CommandRootSpec("curl", "HTTP 调试客户端", [
            CommandSubSpec("-fsSL", "静默跟随重定向"),
            CommandSubSpec("-I", "仅请求响应头"),
            CommandSubSpec("-v", "输出详细握手与报文"),
            CommandSubSpec("-X POST -H 'Content-Type: application/json' -d", "发送 JSON POST 请求"),
        ]),
        CommandRootSpec("tar", "归档压缩工具", [
            CommandSubSpec("-czvf", "创建 .tar.gz 归档"),
            CommandSubSpec("-xzvf", "解压 .tar.gz 归档"),
            CommandSubSpec("-tzvf", "预览归档内容"),
        ]),
    ]

    public static let rootIndex: [String: CommandRootSpec] = Dictionary(
        uniqueKeysWithValues: roots.map { ($0.command, $0) }
    )
}
