//go:build !cgo

package main

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/metacubex/mihomo/component/profile"
	"github.com/metacubex/mihomo/component/profile/cachefile"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/hub/executor"
	"github.com/metacubex/mihomo/tunnel"
	"github.com/sirupsen/logrus"
)

type reloadRunningHook struct {
	observe func()
}

func (h reloadRunningHook) Levels() []logrus.Level { return []logrus.Level{logrus.InfoLevel} }

func (h reloadRunningHook) Fire(entry *logrus.Entry) error {
	// AutoDownloadUI emits this synchronously after OnRunning, before ApplyConfig
	// returns. A populated local UI directory avoids any download or socket.
	if strings.TrimSpace(entry.Message) == "UI already exists, skip downloading" {
		h.observe()
	}
	return nil
}

func reloadGlobalChain() []string {
	var chain []string
	proxy := tunnel.Proxies()["GLOBAL"]
	for proxy != nil && len(chain) < 8 {
		chain = append(chain, proxy.Name())
		proxy = proxy.Unwrap(&C.Metadata{}, false)
	}
	return chain
}

func TestSetupConfigSelectionBeforeRunning(t *testing.T) {
	const homeEnv = "MCLASH_RELOAD_SELECTION_TEST_HOME"
	home := os.Getenv(homeEnv)
	if home == "" {
		// The real executor owns process-wide singletons and background workers.
		// Isolate them instead of restoring a partially applied runtime in tests.
		isolatedHome := scopedTestHomeDir(t)
		cmd := exec.Command(os.Args[0], "-test.run=^TestSetupConfigSelectionBeforeRunning$", "-test.v", "-test.timeout=20s")
		cmd.Env = append(os.Environ(), homeEnv+"="+isolatedHome)
		output, err := cmd.CombinedOutput()
		if err != nil {
			t.Fatalf("isolated reload regression: %v\n%s", err, output)
		}
		t.Logf("%s", output)
		return
	}

	C.SetHomeDir(home)
	isInit.Store(true)
	isRunning = false
	executor.DefaultProviderLoadedHook = func(string) {}
	if err := os.Mkdir(filepath.Join(home, "ui"), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(home, "ui", "index.html"), []byte("fixture"), 0600); err != nil {
		t.Fatal(err)
	}
	config := `
mode: global
mixed-port: 0
find-process-mode: off
log-level: info
external-controller: ""
external-ui: ui
geo-auto-update: false
profile: {store-selected: false}
dns: {enable: false}
tun: {enable: false}
ntp: {enable: false}
proxy-providers:
  fixture:
    type: inline
    health-check: {enable: false}
    payload:
      - {name: Fixture A, type: http, server: 127.0.0.1, port: 1}
      - {name: Fixture B, type: http, server: 127.0.0.1, port: 2}
proxy-groups:
  - {name: Main, type: select, use: [fixture]}
rules: ["MATCH,Main"]
`
	if err := os.WriteFile(filepath.Join(home, "config.yaml"), []byte(config), 0600); err != nil {
		t.Fatal(err)
	}
	var want []string
	activeTest := t
	observations := 0
	logrus.AddHook(reloadRunningHook{observe: func() {
		observations++
		if tunnel.Status() != tunnel.Running {
			activeTest.Errorf("observation did not reach Running: %v", tunnel.Status())
		}
		if got := reloadGlobalChain(); !reflect.DeepEqual(got, want) {
			activeTest.Errorf("Running before setup returned: GLOBAL chain = %v, want %v", got, want)
		}
	}})

	for _, step := range []struct {
		name     string
		selected map[string]string
		chain    []string
		cached   bool
	}{
		{"direct baseline", map[string]string{"GLOBAL": "DIRECT"}, []string{"GLOBAL", "DIRECT"}, false},
		{"provider-only nested reload", map[string]string{"GLOBAL": "Main", "Main": "Fixture B"}, []string{"GLOBAL", "Main", "Fixture B"}, false},
		{"explicit direct reload", map[string]string{"GLOBAL": "DIRECT", "Main": "Fixture B"}, []string{"GLOBAL", "DIRECT"}, false},
		{"SelectedMap overrides cache", map[string]string{"GLOBAL": "Main", "Main": "Fixture B"}, []string{"GLOBAL", "Main", "Fixture B"}, true},
		{"omitted selection restores cache", nil, []string{"GLOBAL", "Main", "Fixture A"}, true},
		{"explicit direct overrides cache", map[string]string{"GLOBAL": "DIRECT"}, []string{"GLOBAL", "DIRECT"}, true},
	} {
		t.Run(step.name, func(t *testing.T) {
			activeTest = t
			if step.cached {
				profile.StoreSelected.Store(true)
				cachefile.Cache().SetSelected("GLOBAL", "Main")
				cachefile.Cache().SetSelected("Main", "Fixture A")
				if err := os.WriteFile(filepath.Join(home, "config.yaml"), []byte(strings.Replace(config, "store-selected: false", "store-selected: true", 1)), 0600); err != nil {
					t.Fatal(err)
				}
			}
			want = step.chain
			before := observations
			params, err := json.Marshal(SetupParams{SelectedMap: step.selected})
			if err != nil {
				t.Fatal(err)
			}
			if message := handleSetupConfig(params); message != "" {
				t.Fatal(message)
			}
			if observations != before+1 {
				t.Fatalf("Running observation count = %d, want 1", observations-before)
			}
			if got := reloadGlobalChain(); !reflect.DeepEqual(got, want) {
				t.Errorf("after setup returned: GLOBAL chain = %v, want %v", got, want)
			}
			if profile.StoreSelected.Load() != step.cached || currentConfig.Profile.StoreSelected != step.cached {
				t.Error("setup changed the configured cache policy")
			}
			if step.cached {
				if got := cachefile.Cache().SelectedMap(); got["GLOBAL"] != "Main" || got["Main"] != "Fixture A" {
					t.Errorf("SelectedMap changed persisted cache: %v", got)
				}
			}
		})
	}
}
