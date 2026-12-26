# goal-driven

[English](README.md) | 简体中文

一套提示词，用于执行耗时长、复杂、但成功与否可以客观验证的任务。Master Agent 不断派发 Worker，直到每一条成功标准都经过它的独立验证。

本项目受 [lidangzzz/goal-driven](https://github.com/lidangzzz/goal-driven) 启发。

```text
while (criteria not met)
{
    let the worker work on solving the problem and achieving the Goal
}
```

## 文件

| 文件 | 使用者 | 作用 |
|---|---|---|
| `Criteria Task Designer.md` | 你最强的对话模型 | 聊需求、生成任务、生成后续任务 |
| `Criteria Task Reviewer.md` | 能读取仓库并运行命令的 Agent，最好与设计用的模型不同 | 独立审核已完成的任务 |
| `Goal-Driven.md` | Master Agent | 派发 Worker、验证每条 Criterion、存检查点、提交 |
| `scripts/` | Master Agent | 后台启动和轮询 Worker（`launch` / `poll`）、运行验证（`verify`），分 `.sh` 和 `.ps1` |

## 前置条件

* 目标项目是一个 git 仓库。
* `Goal-Driven.md` 顶部的 `Worker command` 和 `Worker report` 两行已设置好（见 [Worker 示例](#worker-示例)），且对应的 Worker 命令行工具已安装并能正常运行。
* Master 使用的 shell 是 bash（Linux/macOS）或 PowerShell 7.4+（Windows）。macOS 上 `setsid` 需要从 util-linux 获取，`poll.sh` 里的 `stat -c %Y` 要换成 `stat -f %m`。
* `Goal-Driven.md` 顶部的 `Scripts directory` 一行已改成本仓库 `scripts/` 的绝对路径，且 Master 能读取该目录。
* Master Agent 已加载 `Goal-Driven.md` 作为指令。
* Master 用 Codex 时，在 `~/.codex/config.toml` 里设置 `background_terminal_max_timeout = 3600000`；否则每次等待运行中的命令最多 5 分钟。

## 工作流程

```mermaid
flowchart TD
    A[设计对话：聊需求] --> B[生成任务]
    B --> C[Master 在 goal-driven/* 分支上运行]
    C -->|遇到阻塞停下| D[处理阻塞后恢复]
    D --> C
    C -->|SUCCESS| E[新开对话审核]
    E -->|采纳的意见| F[回到设计对话：生成后续任务]
    F --> C
    E -->|PASS| G[合并最后一个分支]
```

### 1. 聊需求，生成任务

用 `Criteria Task Designer.md` 作为提示词开一个对话。需求和零散的想法可以随便聊，模型会记录哪些已确认、哪些改过、哪些放弃了，并指出会影响 Criteria 的待定决定。

准备好后，让它生成任务。它只输出：

```text
Goal: [[[[[ ... ]]]]]
Criteria for success: [[[[[ ... ]]]]]
```

仔细检查 Criteria。Master 会一直跑到每条 Criterion 都通过为止，Criterion 写松了，它就会把错误的结果判为成功。把这两段文本留个底，恢复任务和审核时都要用。

### 2. 准备

* 切到要作为起点的分支，通常是 `main`。
* 工作区必须干净，即 `git status --short` 没有任何输出。先提交你的修改；不想进 git 的本地文件写进 `.gitignore` 或 `.git/info/exclude`。否则 Master 会停下，请你先处理。

### 3. 运行 Master

脚本不用你在消息里交给 Master。Master 从已加载的 `Goal-Driven.md` 顶部 `Scripts directory` 一行得知脚本位置，所以那一行必须是本仓库 `scripts/` 的绝对路径，例如 `E:/goal-driven/scripts`。

在目标项目的仓库根目录启动 Master 会话，确认它已加载 `Goal-Driven.md`，然后把两段文本发给它。派第一个 Worker 之前，它会：

1. 确认工作区是干净的；
2. 新建分支 `goal-driven/<任务名>` 和任务目录 `.git/goal-driven/<任务名>/`，把起点提交记为基线；
3. 在任务目录里保存 `task.md`（两段文本原文），并按自己的 shell 从 Scripts 目录复制 `launch`、`poll` 和 `verify`（bash 用 `.sh`，PowerShell 7 用 `.ps1`；Windows 上一律用 `.ps1`）。读不到 Scripts 目录时，它会停下报告；
4. 写好 `verification.md`，为每条 Criterion 定下具体的验证命令（只能靠阅读判断的，写明看什么）和预期结果，并先在基线上全部跑一遍。要求新行为的 Criterion 如果在基线上就通过，说明这条命令证明不了什么，必须修正。之后命令固定不变，确需修改时要记下原因。

之后每一轮，Master 把 Worker Prompt 写入 `logs/round-<N>-prompt.md`，用复制来的 `launch` 在后台启动 Worker，用 `poll` 等它结束，再检查改动、运行 `verification.md` 里的每条命令，合格的改动提交为检查点。

**运行期间不要修改工作区。** Master 会把你的改动当成 Worker 的改动，可能提交，也可能丢弃。

查看进度：

* `git log --oneline`：某一轮留下了范围内的改动、且没有让已通过的 Criterion 退化时，会有一个检查点提交；
* `.git/goal-driven/<任务名>/state.md`：已通过和未通过的 Criteria、失败过的方案；
* `.git/goal-driven/<任务名>/verification.md`：每条 Criterion 怎么验证，以及在基线上的结果；
* `.git/goal-driven/<任务名>/logs/`：每轮 Worker 和验证的完整输出。

### 4. 中断与恢复

Master 只会因为 Worker 无法解决的外部阻塞而停下：开工时工作区不干净、Worker 命令或 Scripts 目录不可用、Worker 改动了 HEAD 或 stash、某条 Criterion 在当前环境无法验证，或已证明某条 Criterion 自相矛盾或无法达到。没有进展不算停下的理由，Master 会换个方法继续。

处理完阻塞后，或者 Master 会话意外断开后：停在该任务的 `goal-driven/<任务名>` 分支上，新开 Master 会话，发送**一字不差**的两段文本。Master 会从最后一个检查点接着跑。Master 因额度用完而停掉也按这个方法恢复：它会先确认上一个会话留下的 Worker 已不在运行，再检查、验证未完成那一轮的改动，然后才派下一个 Worker。如果是因为某条 Criterion 停下的，先核对 Master 给出的证据，再发送 Goal 不变、Criteria 改好的两段文本，只有改过的 Criteria 会重新制定验证命令。想换一个 Worker 接着跑，先改好 `Worker command` 和 `Worker report` 两行，恢复后的 Master 会用新的设置。

处理阻塞期间，不要在分支上提交、重置或切换分支，也不要在工作区留下改动：恢复时如果 HEAD 不是最后一个检查点，Master 会直接停下；未提交的改动会被当成未完成那一轮 Worker 的改动处理，可能被丢弃。

### 5. 新开对话审核

Master 输出 `SUCCESS: ALL CRITERIA MET` 后，在能读取仓库、能运行命令的 Agent（例如 Cursor）里**新开**一个对话，粘贴 `Criteria Task Reviewer.md`，并告诉它分支名 `goal-driven/<任务名>`。审核会把分支克隆到临时目录，先只根据 `task.md` 想好怎么证明每条 Criterion 并在那里实际运行，之后才对照 Master 的 `verification.md` 和 `state.md`。你的仓库不会被修改，Master 漏提交的文件也会因为缺失而暴露出来。

独立的审核提示词和对话能让审核不受设计讨论的影响，也能节省设计对话的上下文。审核换一个和设计不同的模型，能减少两边盲点重合。如果审核无法访问仓库，就自己提供任务的两段文本、`git diff <基线>..goal-driven/<任务名>`（基线 HEAD 见 `state.md`）、`verification.md` 和 `state.md`；diff 太大时，先发 `git diff --stat`，再按它的要求逐个文件补充。这种情况下它什么都运行不了，结论最多是 `INCOMPLETE`。

审核会输出 `VERDICT: PASS | FAIL | INCOMPLETE`，以及标为 `[UNMET]`（确实没达标）、`[UNVERIFIED]`（没能运行验证，例如缺少硬件）、`[NEW REQUIREMENT]`（新的明确要求）、`[SUGGESTION]`（主观建议）的意见。`INCOMPLETE` 表示没有发现不达标，但有 Criterion 没跑过验证，合并前需要你自己确认。主观建议由你自己取舍。

### 6. 后续任务

把你采纳的意见贴回设计对话，让它生成后续任务。后续任务会把之前所有任务的 Criteria 逐条写出来作为不能退化的条件，并把放过了 `[UNMET]` 问题的那条 Criterion 改得更严。

如果改在新对话里生成，要把这一串任务里之前每个任务的两段文本也贴进去。

然后停在上一个 `goal-driven/*` 分支上，把后续任务发给 Master，它会从这个分支新建分支。重复审核和后续任务，直到审核通过。

### 7. 合并与清理

Master 不会替你合并。合并这一串任务中**最后一个**分支即可，它包含了所有轮次的改动：

```bash
git switch main
git merge --squash goal-driven/<最后一个任务名>
git commit -m "<描述>"
git branch -D goal-driven/<任务名>    # 这一串里的每个分支
```

`.git/goal-driven/` 下的任务目录不会自动删除，不再需要时手动删掉。

## Worker 示例

Master 使用哪个 Worker，由 `Goal-Driven.md` 顶部的 `Worker command` 和 `Worker report` 两行决定，任务文本不负责选择。要换命令行工具或模型，替换这两行即可。启动脚本会在命令末尾追加 `<提示词>`；需要 `-p` 等提示词参数标志的工具，将该标志写在 `Worker command` 末尾。

agy（默认）：

```text
Worker command: `agy --model gemini-4-neon-high --dangerously-skip-permissions --output-format stream-json -p`
Worker report: the last `{"event":"result"}` line; `result.status` and `result.response`.
```

codex：

```text
Worker command: `codex exec --model gpt-6.2-sol --config model_reasoning_effort=high --dangerously-bypass-approvals-and-sandbox --json`
Worker report: the last `{"type":"item.completed"}` line with `item.type` `"agent_message"`; `item.text`.
```

pi：

```text
Worker command: `pi -a --model llama-local/qwen3.8-27b --mode json -p`
Worker report: the last `{"type":"turn_end"}` line; the text in `message.content`.
```

cursor：

```text
Worker command: `agent --model grok-4.7-xhigh --force --print --output-format stream-json`
Worker report: the last `{"type":"result"}` line; `is_error` and `result`.
```

grok（Grok Build CLI，可执行文件名为 `agent` 或 `grok`）：

```text
Worker command: `agent --model grok-4.7 --reasoning-effort high --always-approve --output-format stream-json -p`
Worker report: the last `{"type":"result"}` line; `is_error`, `subtype` and `result`.
```

claude code（`--print` 配合 `stream-json` 时必须加 `--verbose`）：

```text
Worker command: `claude --model claude-opus-5-5 --dangerously-skip-permissions --verbose --output-format stream-json -p`
Worker report: the last `{"type":"result"}` line; `is_error`, `subtype` and `result`.
```

## 任务目录结构

```text
.git/goal-driven/<任务名>/
├── task.md         # 一字不差的任务两段文本
├── state.md        # 目标、状态、基线、检查点、Criteria、失败过的方案
├── verification.md # 每条 Criterion 的验证命令、预期结果和基线结果
├── launch.* poll.* verify.*  # 按 Master 的 shell 从 scripts/ 复制的脚本（.sh 或 .ps1）
└── logs/
    ├── round-<N>-prompt.md     # 本轮 Worker Prompt
    ├── round-<N>-worker.pid    # Worker 包装进程 PID，修改时间即启动时间
    ├── round-<N>-worker.log    # Worker 原始输出（流式事件）
    ├── round-<N>-worker.exit   # Worker 退出码，仅在退出后写入
    ├── round-<N>-worker.progress  # 工作区指纹，仅在变化时重写，修改时间即最后进展时间
    └── round-<N>-verify-<label>.log  # 一条验证命令的完整输出
```

这些文件都在 `.git/` 里，不会被 git 追踪或提交。一个分支对应一个任务目录，新的 Goal 一定会用新目录。

## 致谢

本项目受 [lidangzzz/goal-driven](https://github.com/lidangzzz/goal-driven) 启发。该项目提出了 Goal-Driven 方法：一个目标（Goal）、一套严格的成功标准（Criteria），以及一个持续驱动子智能体工作、直到标准满足为止的 Master Agent。衷心感谢原作者的思路。
