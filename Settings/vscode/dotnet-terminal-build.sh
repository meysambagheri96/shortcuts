#!/bin/bash
# User-level Ctrl + Shift + B task for .NET workspaces on macOS. VS Code starts this script with the
# workspace directory. The launcher creates a temporary .command file, which Terminal opens to run the
# same script in --run mode. The visible output belongs to Terminal; VS Code receives a copy for its
# MSBuild problem matcher.
# This task only builds. F5 debugging and foreground control are handled by the separate coreclr
# configuration and the External .NET Terminal extension. A workspace-specific default build task may
# take precedence.

# Fail early on an unset argument or failed setup step. Build failures are handled separately because
# the worker must publish their exit status before it exits.
set -eu
# Worker arguments are --run, workspace directory, relative target path and private job directory.
# Rebuild PATH for Terminal because the shell opened by macOS can have a different environment from VS
# Code. Use full diagnostic paths so the problem matcher can locate source files.
if [[ $1 == --run ]]; then
    cd "$2"
    export PATH="/usr/local/share/dotnet:/opt/homebrew/bin:/usr/local/bin:$PATH"
    echo "Building $3"
    # Allow dotnet to fail without exiting the script before the status file is written. Combine stderr
    # and stdout and use tee so the user sees the live output while VS Code can receive the same
    # diagnostics later.
    set +e
    dotnet build "$3" -property:GenerateFullPaths=true 2>&1 | tee "$4/output"
    # Read the first pipeline status immediately. The pipeline's default exit status belongs to tee and
    # could report success after a failed build. Any intervening shell command would replace PIPESTATUS.
    result=${PIPESTATUS[0]}
    set -e
    echo "Build exit code: $result"
    # Write status only after tee has finished. The parent treats a nonempty status file as completion
    # and expects the output to be ready at that point.
    echo "$result" > "$4/status"
    exit "$result"
fi

cd "$1"
# Do not treat an unmatched glob as a literal project name. Prefer a single root .sln or .slnx. Fall
# back to a root project only when no solution exists. Reject ambiguity rather than silently building
# whichever file happens to sort first.
shopt -s nullglob
targets=(*.sln *.slnx)
if (( ! ${#targets[@]} )); then
    targets=(*.*proj)
fi
if (( ${#targets[@]} != 1 )); then
    echo "Open a folder with one solution or project, or use a project-specific build task."
    exit 1
fi
# Create a private job directory per invocation so simultaneous builds cannot share output or status
# files. The launcher owns cleanup through the EXIT trap. No workspace files or shell startup
# configuration are modified.
job=$(mktemp -d /tmp/vscode-build.XXXXXXXX)
trap 'rm -rf "$job"' EXIT
# Quote every argument with Bash %q before generating the executable launcher. The project and workspace
# may contain spaces or shell metacharacters. The relative target starts with ./ so names beginning with
# a hyphen are not options. Restrict execution to the current user.
printf '#!/bin/bash\nexec /bin/bash %q --run %q %q %q\n' "$0" "$PWD" "./${targets[0]}" "$job" > "$job/build.command"
chmod 700 "$job/build.command"
open -a Terminal "$job/build.command"
# Allow up to 30 seconds for the external worker to start writing output or status. The deadline covers
# startup only. If Terminal never starts, fail rather than blocking the build task indefinitely.
for ((i=0; i<300; i++)); do
    [[ -f "$job/output" || -s "$job/status" ]] && break
    sleep .1
done
if [[ ! -f "$job/output" && ! -s "$job/status" ]]; then
    echo "Terminal did not start the build."
    exit 1
fi
# Wait for the worker's completion marker, replay diagnostics for VS Code and return dotnet's exit
# status. There is deliberately no build-time limit. If the worker is killed before writing status,
# cancelling the VS Code task is necessary to leave this wait.
while [[ ! -s "$job/status" ]]; do sleep .2; done
cat "$job/output"
exit "$(cat "$job/status")"
