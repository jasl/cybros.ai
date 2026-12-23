# Terminal requests

`rho run` sends one noninteractive request, prints the result and exits with a code. It is the CLI's single conversational verb; connection, model and plugin management are the CLI's main job.

Before running a request, complete `rho connect`, keep `rho server` running and
choose a model. `rho models --workload text_generation` lists usable model
identifiers. Pass one with `--model provider/model`, or save it with
`rho settings '{"default_model":"provider/model"}'`, replacing the example
identifier with one from the list. A successful connection does not itself select
a default model. See [Connect a host installation](../get-started/connect-a-host-installation.md)
for the complete sequence and [Troubleshooting](troubleshooting.md#host-connection-and-first-request)
for connection and model-selection errors.

```sh
rho run "Summarize the files in this project" --dir /path/on/runner
rho run -p "Summarize the files in this project"
rho run "Explain this image" --attach /path/to/diagram.png
rho run "Check this project" --output-format json --timeout 300
```

| Option | Effect |
| --- | --- |
| `--model PROVIDER/MODEL` | Override the default model for this request |
| `--agent NAME` | Run as a specific Bot or named Agent |
| `--instructions TEXT` | Supply custom instructions for this request |
| `--workspace`, `--runner`, `--dir` | Select the workspace, runner and working directory without changing defaults |
| `-p` | Print the final answer alone |
| `--output-format json` | Print a result document; `stream-json` prints events followed by the final result |
| `--attach PATH` | Attach a file the daemon can read; repeatable |
| `--code-mode` / `--no-code-mode` | Override the conversation's code-mode choice |
| `--until CMD` / `--attempts N` | Repeat bounded attempts until `CMD` succeeds or `N` attempts are spent ([Until mode](plugins-and-code-mode.md#until-mode)) |
| `--timeout SECONDS` | Stop waiting after the limit |

Normal output includes the conversation ID so its history can be found later.

On a TTY, normal text output reports `working`, then `done`, `error` or `idle` (canceled or interrupted) to terminals that understand [OSC 7501](https://www.superlogical.com/rex/docs/build/program-status). Pipes, `-p`, JSON and stream-JSON receive only their usual output.

## Decisions

`rho run` cannot ask you to approve a tool: it denies calls that would park for approval and lets the model continue. The configured rules still apply, so most calls run normally. If the model asks a human question or execution otherwise needs a person, `run` stops its work and exits with `2`. Use the browser, Telegram or an editor for work that needs those decisions.

## Exit codes

| Exit code | Meaning |
| --- | --- |
| `0` | The turn completed |
| `1` | Failure, refusal, external cancellation or usage error |
| `2` | Human intervention or timeout; the command stops its work |
| `130` | Interrupted by SIGINT or SIGTERM; the command stops its work |

A completed turn can still report a limitation or an unsuccessful task. Inspect the answer and the relevant checks before treating it as a successful delivery.

In the Docker stack, use `./cybros rho run "..." --model provider/model` from the installation directory; file paths refer to paths inside the rho container.
