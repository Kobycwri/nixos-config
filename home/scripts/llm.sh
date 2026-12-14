#!/usr/bin/env bash
# Run a local GGUF model on the GTX 1660 SUPER.
#
# The weights are not in the store: a GGUF file lives in $LLM_MODELS (default
# ~/Models) and is found here by preset name. `--fit on` is what makes a 5-6 GB
# model usable on this 6 GB card: llama.cpp drops GPU layers and context until
# the model and its KV cache fit in device memory, instead of failing to
# allocate. Without it the largest preset here would need more VRAM than the
# card has and llama.cpp would refuse to load.
#
# Everything after the preset is passed straight to llama.cpp, so `llm qwen -c
# 16384` and `llm serve sec --port 9000` reach the subcommand unchanged.
set -euo pipefail

model_dir="${LLM_MODELS:-$HOME/Models}"

usage() {
	cat <<'EOF'
usage: llm [chat|serve] <preset> [llama.cpp args...]

presets:
  sec     Foundation-Sec-8B-Reasoning-Q4_K_M   Cisco security reasoning model
  qwen    Qwen3.5-9B-Q4_K_M                     general assistant

  llm sec                     interactive chat (chat is the default command)
  llm serve qwen              llama-server on 127.0.0.1:8080, OpenAI-compatible
  llm serve sec --port 9000   any extra argument is passed to llama.cpp

GGUF files are read from $LLM_MODELS (default ~/Models) and are not fetched by
this script. Both presets name the repository the file comes from when it is
missing.
EOF
}

# Where a preset's file comes from, for the "not found" message.
preset_source() {
	case $1 in
	sec) printf '%s\n' "fdtn-ai/Foundation-Sec-8B-Reasoning-Q4_K_M-GGUF" ;;
	qwen) printf '%s\n' "unsloth/Qwen3.5-9B-GGUF" ;;
	esac
}

model_for() {
	local preset=$1 pattern
	case $preset in
	sec) pattern="$model_dir/Foundation-Sec-8B-Reasoning*Q4_K_M*.gguf" ;;
	qwen) pattern="$model_dir/Qwen3.5-9B*Q4_K_M*.gguf" ;;
	*) return 1 ;;
	esac

	local -a found
	# compgen exits non-zero when the glob matches nothing, which `set -e`
	# would otherwise turn into a silent failure.
	mapfile -t found < <(compgen -G "$pattern" || true)

	if [ "${#found[@]}" -eq 0 ]; then
		echo "llm: no file for '$preset' in $model_dir" >&2
		echo "llm: expected something like $(basename "$pattern")" >&2
		echo "llm: the Q4_K_M GGUF is published as $(preset_source "$preset")" >&2
		return 1
	fi

	# A partial download or a second quant would make the choice arbitrary, and
	# the wrong one fails much later with a confusing error.
	if [ "${#found[@]}" -gt 1 ]; then
		echo "llm: '$preset' matches ${#found[@]} files in $model_dir:" >&2
		printf '  %s\n' "${found[@]}" >&2
		echo "llm: keep one, or point LLM_MODELS at a directory with one" >&2
		return 1
	fi

	printf '%s\n' "${found[0]}"
}

mode=chat
if [ "$#" -gt 0 ]; then
	case $1 in
	-h | --help | help)
		usage
		exit 0
		;;
	chat | serve)
		mode=$1
		shift
		;;
	esac
fi

if [ "$#" -eq 0 ]; then
	usage >&2
	exit 2
fi

preset=$1
shift

if ! model=$(model_for "$preset"); then
	exit 1
fi

# --fit lets llama.cpp size the offload and context to the card; --fit-ctx
# keeps it from shrinking the prompt window below what a log or CVE digest
# needs. --jinja uses the chat template the GGUF carries, which is what makes
# Foundation-Sec's reasoning trace and Qwen's thinking mode behave as trained.
common=(-m "$model" --fit on --fit-ctx 4096 --jinja)

# `llama` is the dispatcher this release installs as the main program; the
# separate llama-cli is the non-interactive one and rejects `llm`'s chat path.
case $mode in
chat) exec llama cli "${common[@]}" "$@" ;;
serve) exec llama serve "${common[@]}" --host 127.0.0.1 --port 8080 "$@" ;;
esac
