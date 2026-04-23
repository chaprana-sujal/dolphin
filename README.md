# Dolphin: Noise-encrypted Multiplexed Docker Bridge

Dolphin is a secure tunnel and interactive dashboard for managing remote Docker daemons. Instead of exposing your Docker socket insecurely over the internet, Dolphin uses the **Noise Protocol Framework** for authenticated and encrypted communication, multiplexing traffic over a single TCP connection.

This standalone repository contains two main applications:
1. **`dolphin`**: The client application (CLI proxy and TUI dashboard).
2. **`dolphin-agent`**: The server-side agent that connects to the local Docker daemon and listens for secure client connections.

---

## 🔒 Architecture & Security

Dolphin utilizes the Noise protocol for mutual authentication and encryption, meaning both the client and server must trust each other's cryptographic keys. Yamux is used to multiplex multiple streams (like dashboard updates and CLI commands) over a single connection.

```mermaid
graph LR
    subgraph "Local Machine (Client)"
        T["TUI Dashboard"]
        CLI["Docker CLI"]
        D["Dolphin Client\n(localhost:2375)"]
        
        T -->|Internal| D
        CLI -->|HTTP/TCP| D
    end

    subgraph "Secure Network"
        direction LR
        D <==>|"Noise Encrypted + Yamux Multiplexed"| A
    end

    subgraph "Remote Server (Agent)"
        A["Dolphin Agent\n(0.0.0.0:7777)"]
        S["Docker Socket\n(/var/run/docker.sock)"]
        
        A -->|HTTP/Unix| S
    end
```

---

## 🚀 Getting Started Guide

Follow these steps to establish a secure connection between your **Local Machine** and your **Remote Server**.

### Prerequisites
- **Go 1.21+** installed on your Local Machine.
- **Docker** installed and running on the Remote Server.

### Step 1: Build the Binaries (Local Machine)
Compile both the client and the agent binaries using the setup script:

```bash
./dolphin-setup.sh build
```
*This creates the `dolphin` and `dolphin-agent` executables in your current directory.*

### Step 2: Generate Cryptographic Keys (Local Machine)
Generate your secure identity keys:

```bash
./dolphin-setup.sh keygen
```
**Important:** This command will output your **Client Public Key** and generate two folders in `~/.dolphin`:
- `~/.dolphin/client/` (Keep this on your Local Machine)
- `~/.dolphin/server/` (You must move this to your Remote Server)

### Step 3: Deploy the Agent (Remote Server)
1. Copy the compiled `dolphin-agent` binary and the `~/.dolphin/server/` directory from your Local Machine to your Remote Server using `scp` or `rsync`.
2. Log into your Remote Server.
3. Start the agent, providing the **Client Public Key** (from Step 2) so the server trusts your local machine:

```bash
# Replace <CLIENT_PUBLIC_KEY> with your generated hex string
./dolphin-agent --bind 0.0.0.0:7777 --identity ~/.dolphin/server --authorized <CLIENT_PUBLIC_KEY>
```
*The agent is now securely listening on port 7777.*

### Step 4: Connect the Tunnel (Local Machine)
Back on your Local Machine, run the connect script and point it to your Remote Server's IP address:

```bash
./dolphin-setup.sh connect <REMOTE_SERVER_IP>:7777
```
This establishes the secure tunnel and exposes the remote Docker daemon locally at `127.0.0.1:2375`.

### Step 5: Manage Docker
With the tunnel running, interact with the remote Docker daemon as if it were local!

**Option A: Use standard Docker commands**
Open a new terminal window on your local machine:
```bash
export DOCKER_HOST="tcp://127.0.0.1:2375"
docker ps
```

**Option B: Launch the Interactive TUI Dashboard**
Dolphin includes a built-in Terminal UI (TUI) to monitor containers interactively:
```bash
./dolphin-setup.sh dashboard <REMOTE_SERVER_IP>:7777
```

---

## ⚙️ Advanced Configuration

### Environment Variables
When using `dolphin-setup.sh`, you can configure its behavior with these variables:
- `DOLPHIN_DIR`: Key storage directory (default: `~/.dolphin`)
- `DOLPHIN_BIND`: Client proxy address (default: `127.0.0.1:2375`)
- `DOLPHIN_AGENT_BIND`: Agent listen address (default: `0.0.0.0:7777`)
- `DOLPHIN_DOCKER_SOCKET`: Docker socket path (default: auto-detected)

### License
This project is licensed under the MIT License. See the `LICENSE` file for details.
