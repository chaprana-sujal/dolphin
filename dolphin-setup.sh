#!/usr/bin/env bash
#
# dolphin-setup.sh — One-shot setup & launcher for Dolphin Secure Tunnel
#
# Usage:
#   ./dolphin-setup.sh keygen          Generate client & server identity keys
#   ./dolphin-setup.sh agent           Start the agent on this machine
#   ./dolphin-setup.sh connect <host>  Connect to a remote agent
#   ./dolphin-setup.sh dashboard <host> Launch the TUI dashboard
#   ./dolphin-setup.sh build           Compile both binaries from source
#
set -euo pipefail

DOLPHIN_DIR="${DOLPHIN_DIR:-$HOME/.dolphin}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
BOLD='\033[1m'
NC='\033[0m'

log()  { echo -e "${CYAN}[dolphin]${NC} $*"; }
ok()   { echo -e "${GREEN}[  ✓  ]${NC} $*"; }
warn() { echo -e "${YELLOW}[  !  ]${NC} $*"; }
err()  { echo -e "${RED}[  ✗  ]${NC} $*" >&2; }

# Resolve binary paths. Prefer local build, then PATH.
find_binary() {
    local name="$1"
    if [[ -x "$SCRIPT_DIR/$name" ]]; then
        echo "$SCRIPT_DIR/$name"
    elif command -v "$name" &>/dev/null; then
        command -v "$name"
    else
        echo ""
    fi
}

DOLPHIN_BIN="$(find_binary dolphin)"
AGENT_BIN="$(find_binary dolphin-agent)"

# ─── Commands ──────────────────────────────────────────────────────────────────

cmd_build() {
    log "Building Dolphin binaries..."
    cd "$SCRIPT_DIR"
    go mod tidy
    go build -o dolphin main.go
    go build -o dolphin-agent cmd/agent/main.go
    ok "Built: ${BOLD}dolphin${NC} and ${BOLD}dolphin-agent${NC}"
    DOLPHIN_BIN="$SCRIPT_DIR/dolphin"
    AGENT_BIN="$SCRIPT_DIR/dolphin-agent"
}

cmd_keygen() {
    require_dolphin

    local client_dir="$DOLPHIN_DIR/client"
    local server_dir="$DOLPHIN_DIR/server"
    
    log "Generating client identity..."
    "$DOLPHIN_BIN" keygen -i "$client_dir"
    echo ""

    log "Generating server identity..."
    "$DOLPHIN_BIN" keygen -i "$server_dir"
    echo ""

    # Extract the client public key for convenient copy-paste
    local client_pub
    client_pub=$("$DOLPHIN_BIN" keygen -i "$client_dir" 2>/dev/null | grep "Public Key:" | awk '{print $3}')

    echo ""
    echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${GREEN}Keys generated successfully!${NC}"
    echo ""
    echo -e "  Client keys:  ${CYAN}$client_dir${NC}"
    echo -e "  Server keys:  ${CYAN}$server_dir${NC}"
    echo ""
    echo -e "  ${BOLD}To start the agent on a remote server, copy:${NC}"
    echo -e "    ${YELLOW}$server_dir/${NC}  → the remote machine"
    echo ""
    echo -e "  ${BOLD}Then run on the remote server:${NC}"
    echo -e "    ${CYAN}./dolphin-agent -i /path/to/server_keys -a $client_pub${NC}"
    echo ""
    echo -e "  ${BOLD}Then connect from this machine:${NC}"
    echo -e "    ${CYAN}./dolphin-setup.sh connect <remote-ip>${NC}"
    echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
}

cmd_agent() {
    require_agent

    local server_dir="$DOLPHIN_DIR/server"
    local bind_addr="${DOLPHIN_AGENT_BIND:-0.0.0.0:7777}"
    local socket="${DOLPHIN_DOCKER_SOCKET:-}"
    local auth_key="${1:-}"

    if [[ ! -f "$server_dir/identity" ]]; then
        warn "No server identity found. Generating one..."
        require_dolphin
        "$DOLPHIN_BIN" keygen -i "$server_dir"
    fi

    if [[ -z "$auth_key" ]]; then
        echo ""
        echo -e "${YELLOW}No authorized client key provided.${NC}"
        echo -e "The agent will accept ${RED}ANY${NC} client. This is insecure!"
        echo ""
        read -rp "Enter the client public key to authorize (or press Enter to skip): " auth_key
    fi

    local args=( -i "$server_dir" -b "$bind_addr" )
    [[ -n "$auth_key" ]] && args+=( -a "$auth_key" )
    [[ -n "$socket" ]]   && args+=( -s "$socket" )

    log "Starting dolphin-agent on ${BOLD}$bind_addr${NC}..."
    exec "$AGENT_BIN" "${args[@]}"
}

cmd_connect() {
    require_dolphin

    local host="${1:-}"
    if [[ -z "$host" ]]; then
        err "Usage: $0 connect <host[:port]>"
        exit 1
    fi

    local client_dir="$DOLPHIN_DIR/client"
    local bind="${DOLPHIN_BIND:-127.0.0.1:2375}"

    if [[ ! -f "$client_dir/identity" ]]; then
        warn "No client identity found. Generating one..."
        "$DOLPHIN_BIN" keygen -i "$client_dir"
    fi

    log "Connecting to ${BOLD}$host${NC}..."
    log "Local proxy will bind to ${BOLD}$bind${NC}"
    echo ""
    echo -e "  ${BOLD}In another terminal, run:${NC}"
    echo -e "    ${CYAN}export DOCKER_HOST=\"tcp://$bind\"${NC}"
    echo -e "    ${CYAN}docker ps${NC}"
    echo ""

    if ! command -v docker &>/dev/null; then
        warn "Docker CLI not found locally. The tunnel will connect, but you won't be able to run standard docker commands."
        echo ""
    fi

    exec "$DOLPHIN_BIN" connect "$host" -i "$client_dir" -b "$bind"
}

cmd_dashboard() {
    require_dolphin

    local host="${1:-}"
    if [[ -z "$host" ]]; then
        err "Usage: $0 dashboard <host[:port]>"
        exit 1
    fi

    local client_dir="$DOLPHIN_DIR/client"

    if [[ ! -f "$client_dir/identity" ]]; then
        warn "No client identity found. Generating one..."
        "$DOLPHIN_BIN" keygen -i "$client_dir"
    fi

    log "Launching TUI dashboard for ${BOLD}$host${NC}..."
    exec "$DOLPHIN_BIN" dashboard "$host" -i "$client_dir"
}

# ─── Helpers ───────────────────────────────────────────────────────────────────

require_dolphin() {
    if [[ -z "$DOLPHIN_BIN" ]]; then
        warn "dolphin binary not found. Building from source..."
        cmd_build
    fi
}

require_agent() {
    if [[ -z "$AGENT_BIN" ]]; then
        warn "dolphin-agent binary not found. Building from source..."
        cmd_build
    fi
}

usage() {
    echo ""
    echo -e "${BOLD}🐬 Dolphin Secure Tunnel${NC}"
    echo ""
    echo -e "  ${CYAN}$0 build${NC}              Compile both binaries"
    echo -e "  ${CYAN}$0 keygen${NC}             Generate client + server keys"
    echo -e "  ${CYAN}$0 agent [pubkey]${NC}     Start the agent (server side)"
    echo -e "  ${CYAN}$0 connect <host>${NC}     Connect CLI proxy to remote agent"
    echo -e "  ${CYAN}$0 dashboard <host>${NC}   Launch TUI dashboard"
    echo ""
    echo -e "  ${BOLD}Environment variables:${NC}"
    echo -e "    DOLPHIN_DIR             Key storage dir (default: ~/.dolphin)"
    echo -e "    DOLPHIN_BIND            Client proxy address (default: 127.0.0.1:2375)"
    echo -e "    DOLPHIN_AGENT_BIND      Agent listen address (default: 0.0.0.0:7777)"
    echo -e "    DOLPHIN_DOCKER_SOCKET   Docker socket path (default: auto-detected)"
    echo ""
}

# ─── Main ──────────────────────────────────────────────────────────────────────

case "${1:-}" in
    build)     cmd_build ;;
    keygen)    cmd_keygen ;;
    agent)     shift; cmd_agent "$@" ;;
    connect)   shift; cmd_connect "$@" ;;
    dashboard) shift; cmd_dashboard "$@" ;;
    *)         usage ;;
esac
