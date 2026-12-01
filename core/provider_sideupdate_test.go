package main

import (
	"errors"
	"path/filepath"
	"testing"
	"time"

	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/component/resource"
	C "github.com/metacubex/mihomo/constant"
	P "github.com/metacubex/mihomo/constant/provider"
	rp "github.com/metacubex/mihomo/rules/provider"
	"github.com/metacubex/mihomo/tunnel"
)

func TestSideUpdateExternalProviderPropagatesErrorsAndHandlesRuleSets(t *testing.T) {
	dir := t.TempDir()
	rp.SetTunnel(tunnel.Tunnel)

	ruleVehicle := resource.NewFileVehicle(filepath.Join(dir, "rules.yaml"))
	ruleProvider := rp.NewRuleSetProvider(
		"test-rules",
		P.Domain,
		P.YamlRule,
		time.Hour,
		ruleVehicle,
		nil,
		nil,
		nil,
	)
	if err := sideUpdateExternalProvider(ruleProvider, []byte(":::invalid-yaml:::")); err == nil {
		t.Fatal("expected malformed rule-set YAML to return an error")
	}
	if err := sideUpdateExternalProvider(ruleProvider, []byte("payload:\n  - '+.example.com'\n")); err != nil {
		t.Fatalf("expected valid rule-set side update to succeed, got: %v", err)
	}
	if ruleProvider.Count() != 1 {
		t.Fatalf("expected rule count 1, got %d", ruleProvider.Count())
	}

	proxyVehicle := resource.NewFileVehicle(filepath.Join(dir, "proxies.yaml"))
	hc := provider.NewHealthCheck(nil, "https://www.gstatic.com/generate_204", 5000, 0, true, nil)
	proxyProvider, err := provider.NewProxySetProvider(
		"test-proxies",
		time.Hour,
		nil,
		func(buf []byte) ([]C.Proxy, error) {
			return nil, errors.New("parse proxy failure")
		},
		proxyVehicle,
		hc,
	)
	if err != nil {
		t.Fatal(err)
	}
	if err := sideUpdateExternalProvider(proxyProvider, []byte("proxies: []\n")); err == nil {
		t.Fatal("expected proxy-provider parse failure to be returned, not swallowed")
	}
}
