#!/bin/bash
set -eu
if [[ $1 == --run ]]; then
    cd "$2"
    export PATH="/usr/local/share/dotnet:/opt/homebrew/bin:/usr/local/bin:$PATH"
    echo "Building $3"
    set +e
    dotnet build "$3" -property:GenerateFullPaths=true 2>&1 | tee "$4/output"
    result=${PIPESTATUS[0]}
    set -e
    echo "Build exit code: $result"
    echo "$result" > "$4/status"
    exit "$result"
fi

cd "$1"
shopt -s nullglob
targets=(*.sln *.slnx)
if (( ! ${#targets[@]} )); then
    targets=(*.*proj)
fi
if (( ${#targets[@]} != 1 )); then
    echo "Open a folder with one solution or project, or use a project-specific build task."
    exit 1
fi
job=$(mktemp -d /tmp/vscode-build.XXXXXXXX)
trap 'rm -rf "$job"' EXIT
printf '#!/bin/bash\nexec /bin/bash %q --run %q %q %q\n' "$0" "$PWD" "./${targets[0]}" "$job" > "$job/build.command"
chmod 700 "$job/build.command"
open -a Terminal "$job/build.command"
for ((i=0; i<300; i++)); do
    [[ -f "$job/output" || -s "$job/status" ]] && break
    sleep .1
done
if [[ ! -f "$job/output" && ! -s "$job/status" ]]; then
    echo "Terminal did not start the build."
    exit 1
fi
while [[ ! -s "$job/status" ]]; do sleep .2; done
cat "$job/output"
exit "$(cat "$job/status")"
