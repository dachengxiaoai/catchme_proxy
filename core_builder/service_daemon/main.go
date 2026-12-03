package main

import (
	"encoding/json"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"os/signal"
	"runtime"
	"sync"
	"syscall"
)

// CatchMe Privileged Helper Daemon (Windows Service / macOS LaunchDaemon)
// 职责：
// 1. 以系统权限安全拉起/停止 sing-box TUN 虚拟网卡模式，避免用户每次开关都弹出 UAC/管理员密码框
// 2. 异常断网自愈守护：当检测到退出信号或重置请求时，强制清理残留的系统代理设置，防止浏览器无法上网

type ControlPayload struct {
	ConfigPath string `json:"configPath"`
	BinPath    string `json:"binPath"`
}

var (
	mu      sync.Mutex
	coreCmd *exec.Cmd
)

func main() {
	mux := http.NewServeMux()

	mux.HandleFunc("/v1/start", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		var req ControlPayload
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		if err := startSingBox(req.BinPath, req.ConfigPath); err != nil {
			http.Error(w, err.Error(), http.StatusInternalServerError)
			return
		}
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"ok":true}`))
	})

	mux.HandleFunc("/v1/stop", func(w http.ResponseWriter, r *http.Request) {
		stopSingBoxAndHealProxy()
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"ok":true}`))
	})

	// 仅绑定本地回环接口，杜绝局域网未授权调用
	listener, err := net.Listen("tcp", "127.0.0.1:19091")
	if err != nil {
		log.Fatalf("helper listen failed: %v", err)
	}
	fmt.Println("CatchMe Helper Service listening on 127.0.0.1:19091")

	go func() {
		sigCh := make(chan os.Signal, 1)
		signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)
		<-sigCh
		stopSingBoxAndHealProxy()
		os.Exit(0)
	}()

	log.Fatal(http.Serve(listener, mux))
}

func startSingBox(binPath, configPath string) error {
	mu.Lock()
	defer mu.Unlock()

	if coreCmd != nil && coreCmd.Process != nil {
		_ = coreCmd.Process.Kill()
	}
	cmd := exec.Command(binPath, "run", "-c", configPath)
	if err := cmd.Start(); err != nil {
		return err
	}
	coreCmd = cmd
	return nil
}

func stopSingBoxAndHealProxy() {
	mu.Lock()
	defer mu.Unlock()

	if coreCmd != nil && coreCmd.Process != nil {
		_ = coreCmd.Process.Kill()
		coreCmd = nil
	}

	// 异常恢复清理：强制关闭残留系统代理开关
	if runtime.GOOS == "windows" {
		_ = exec.Command("reg", "add",
			`HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings`,
			"/v", "ProxyEnable", "/t", "REG_DWORD", "/d", "0", "/f").Run()
	} else if runtime.GOOS == "darwin" {
		_ = exec.Command("networksetup", "-setwebproxystate", "Wi-Fi", "off").Run()
		_ = exec.Command("networksetup", "-setsecurewebproxystate", "Wi-Fi", "off").Run()
		_ = exec.Command("networksetup", "-setsocksfirewallproxystate", "Wi-Fi", "off").Run()
	}
}
