package main

import (
	"bytes"
	"cmp"
	"context"
	"encoding/json"
	"fmt"
	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/outboundgroup"
	"github.com/metacubex/mihomo/common/convert"
	"github.com/metacubex/mihomo/common/observable"
	"github.com/metacubex/mihomo/common/utils"
	"github.com/metacubex/mihomo/component/mmdb"
	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/component/updater"
	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/constant/features"
	cp "github.com/metacubex/mihomo/constant/provider"
	"github.com/metacubex/mihomo/hub/executor"
	"github.com/metacubex/mihomo/hub/route"
	"github.com/metacubex/mihomo/log"
	"github.com/metacubex/mihomo/tunnel"
	"github.com/metacubex/mihomo/tunnel/statistic"
	"golang.org/x/exp/slices"
	"net"
	"runtime"
	"runtime/debug"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

var (
	isInit                 atomic.Bool
	externalProviders      = map[string]cp.Provider{}
	logMu                  sync.Mutex
	logSubscriber          observable.Subscription[log.Event]
	userLogActive          atomic.Bool
	reqWindowSec           atomic.Int64
	reqWindowCount         atomic.Int64
	tunAutoDetectWindowSec atomic.Int64
	tunAutoDetectCount     atomic.Int64
)

func shouldThrottleTunAutoDetectLog(logData log.Event) bool {
	if strings.HasPrefix(logData.Payload, "[TUN] default interface changed") {
		tunAutoDetectWindowSec.Store(0)
		tunAutoDetectCount.Store(0)
		return false
	}
	if !strings.HasPrefix(logData.Payload, "[TUN] Auto detect interface for ") {
		return false
	}
	if logData.LogLevel < log.WARNING {
		return true
	}
	nowSec := time.Now().Unix()
	prevSec := tunAutoDetectWindowSec.Load()
	if prevSec != nowSec {
		if tunAutoDetectWindowSec.CompareAndSwap(prevSec, nowSec) {
			tunAutoDetectCount.Store(0)
		}
	}
	return tunAutoDetectCount.Add(1) > 2
}

func handleInitClash(paramsString string) bool {
	runLock.Lock()
	defer runLock.Unlock()
	var params = InitParams{}
	err := json.Unmarshal([]byte(paramsString), &params)
	if err != nil {
		return false
	}
	version = params.Version
	if err := validateHomeDirectory(params.HomeDir); err != nil {
		log.Errorln("[APP] Invalid home directory: %v", err)
		return false
	}
	if isPrivilegedProcess() {
		root, rootErr := openDataRoot(params.HomeDir)
		if rootErr != nil {
			log.Errorln("[APP] Invalid privileged data root: %v", rootErr)
			return false
		}
		_ = root.Close()
	}
	constant.SetHomeDir(params.HomeDir)
	isInit.Store(true)
	return true
}

func handleStartListener() bool {
	runLock.Lock()
	defer runLock.Unlock()
	isRunning = true
	updateListeners()
	if err := verifyTunActiveIfRequested(); err != nil {
		return false
	}
	resolver.ResetConnection()
	return true
}

func handleStopListener() bool {
	runLock.Lock()
	defer runLock.Unlock()
	isRunning = false
	stopListeners()
	resolver.ResetConnection()
	return true
}

func handleGetIsInit() bool {
	return isInit.Load()
}

func handleForceGC() {
	log.Infoln("[APP] request force GC")
	runtime.GC()
	if features.Android {
		debug.FreeOSMemory()
	}
}

func handleShutdown() bool {
	runLock.Lock()
	defer runLock.Unlock()
	isRunning = false
	stopListeners()
	executor.Shutdown()
	handleForceGC()
	isInit.Store(false)
	return true
}

func parseProfileConfigBytes(buf []byte) (*config.RawConfig, error) {
	if len(buf) > maxProfileConfigBytes {
		return nil, fmt.Errorf("订阅配置文件体积超过 %d MB 安全上限", maxProfileConfigBytes/(1024*1024))
	}
	buf = bytes.TrimPrefix(buf, []byte{0xEF, 0xBB, 0xBF})
	trimmed := bytes.TrimSpace(buf)
	if len(trimmed) == 0 {
		return nil, fmt.Errorf("订阅返回内容为空，请检查订阅链接是否有效或已过期")
	}
	if bytes.Count(trimmed, []byte("*")) > 2048 && bytes.Count(trimmed, []byte("&")) > 64 {
		return nil, fmt.Errorf("订阅配置包含异常密集的 YAML 锚点引用，已拒绝解析")
	}
	headLen := len(trimmed)
	if headLen > 512 {
		headLen = 512
	}
	headLower := strings.ToLower(string(trimmed[:headLen]))
	if strings.HasPrefix(headLower, "<!doctype html") || strings.HasPrefix(headLower, "<html") {
		return nil, fmt.Errorf("订阅链接返回了网页（HTML）而非代理配置，请使用 Clash / 通用订阅地址（勿粘贴官网首页）")
	}

	rawCfg, yamlErr := config.UnmarshalRawConfig(buf)
	if yamlErr == nil && rawCfg != nil &&
		(len(rawCfg.Proxy) > 0 ||
			len(rawCfg.ProxyProvider) > 0 ||
			len(rawCfg.ProxyGroup) > 0 ||
			len(rawCfg.Rule) > 0) {
		return rawCfg, nil
	}

	if proxies, convErr := convert.ConvertsV2Ray(buf); convErr == nil && len(proxies) > 0 {
		converted := config.DefaultRawConfig()
		converted.Proxy = proxies
		names := make([]string, 0, len(proxies)+1)
		for _, p := range proxies {
			if name, ok := p["name"].(string); ok && strings.TrimSpace(name) != "" {
				names = append(names, name)
			}
		}
		names = append(names, "DIRECT")
		converted.ProxyGroup = []map[string]any{
			{
				"name":    "PROXY",
				"type":    "select",
				"proxies": names,
			},
		}
		converted.Rule = []string{
			"GEOIP,CN,DIRECT",
			"MATCH,PROXY",
		}
		return converted, nil
	}

	if len(trimmed) > 0 && trimmed[0] == '{' {
		var apiErr map[string]any
		if json.Unmarshal(trimmed, &apiErr) == nil {
			for _, k := range []string{"message", "msg", "error", "detail"} {
				if v, ok := apiErr[k].(string); ok && strings.TrimSpace(v) != "" {
					cleanMsg := strings.TrimSpace(v)
					if len(cleanMsg) > 120 {
						cleanMsg = cleanMsg[:120]
					}
					return nil, fmt.Errorf("订阅接口返回错误：%s", cleanMsg)
				}
			}
		}
	}

	if yamlErr != nil {
		return nil, yamlErr
	}
	if rawCfg == nil || (len(rawCfg.Proxy) == 0 && len(rawCfg.ProxyProvider) == 0 && len(rawCfg.ProxyGroup) == 0 && len(rawCfg.Rule) == 0) {
		return nil, fmt.Errorf("订阅返回内容未包含任何有效代理节点或规则，请确认订阅链接有效且未过期")
	}
	return rawCfg, nil
}

func handleValidateConfig(path string) string {
	buf, err := readConfigScoped(path)
	if err != nil {
		return err.Error()
	}
	_, err = parseProfileConfigBytes(buf)
	if err != nil {
		return err.Error()
	}
	return ""
}

func handleGetProxies() ProxiesData {
	runLock.Lock()
	defer runLock.Unlock()

	nameList := config.GetProxyNameList()

	proxies := tunnel.AllProxies()

	hasGlobal := false

	allNames := make([]string, 0, len(nameList)+1)

	for _, name := range nameList {
		if name == "GLOBAL" {
			hasGlobal = true
		}

		p, ok := proxies[name]
		if !ok || p == nil {
			continue
		}
		switch p.Type() {
		case constant.Selector, constant.URLTest, constant.Fallback, constant.Relay, constant.LoadBalance:
			allNames = append(allNames, name)
		default:
		}
	}

	if !hasGlobal {
		if p, ok := proxies["GLOBAL"]; ok && p != nil {
			allNames = append([]string{"GLOBAL"}, allNames...)
		}
	}

	return ProxiesData{
		All:     allNames,
		Proxies: proxies,
	}
}

func handleChangeProxy(data string, fn func(string string)) {
	runLock.Lock()
	defer runLock.Unlock()
	var params = &ChangeProxyParams{}
	err := json.Unmarshal([]byte(data), params)
	if err != nil {
		fn(err.Error())
		return
	}
	if params.GroupName == nil || params.ProxyName == nil {
		fn("Missing group or proxy name")
		return
	}
	groupName := *params.GroupName
	proxyName := *params.ProxyName
	proxies := tunnel.AllProxies()
	group, ok := proxies[groupName]
	if !ok || group == nil {
		fn("Not found group")
		return
	}
	adapterProxy, ok := group.(*adapter.Proxy)
	if !ok {
		fn("Group is not selectable")
		return
	}
	selector, ok := adapterProxy.ProxyAdapter.(outboundgroup.SelectAble)
	if !ok {
		fn("Group is not selectable")
		return
	}
	if proxyName == "" {
		selector.ForceSet(proxyName)
	} else {
		err = selector.Set(proxyName)
	}
	if err != nil {
		fn(err.Error())
		return
	}
	fn("")
}

func handleGetTraffic(onlyStatisticsProxy bool) string {
	up, down := statistic.DefaultManager.NowTraffic(onlyStatisticsProxy)
	traffic := map[string]int64{
		"up":   up,
		"down": down,
	}
	data, err := json.Marshal(traffic)
	if err != nil {
		logError("Error: %s", err)
		return ""
	}
	return string(data)
}

func handleGetTotalTraffic(onlyStatisticsProxy bool) string {
	up, down := statistic.DefaultManager.TotalTraffic(onlyStatisticsProxy)
	traffic := map[string]int64{
		"up":   up,
		"down": down,
	}
	data, err := json.Marshal(traffic)
	if err != nil {
		logError("Error: %s", err)
		return ""
	}
	return string(data)
}

func handleResetTraffic() {
	statistic.DefaultManager.ResetStatistic()
}

func handleAsyncTestDelay(paramsString string, fn func(string)) {
	mBatch.Go(paramsString, func() (bool, error) {
		var params = &TestDelayParams{}
		err := json.Unmarshal([]byte(paramsString), params)
		if err != nil {
			fn("")
			return false, nil
		}

		expectedStatus, err := utils.NewUnsignedRanges[uint16]("")
		if err != nil {
			fn("")
			return false, nil
		}

		ctx, cancel := context.WithTimeout(context.Background(), time.Millisecond*time.Duration(params.Timeout))
		defer cancel()

		proxies := tunnel.AllProxies()
		proxy := proxies[params.ProxyName]

		delayData := &Delay{
			Name: params.ProxyName,
		}

		if proxy == nil {
			delayData.Value = -1
			data, _ := json.Marshal(delayData)
			fn(string(data))
			return false, nil
		}

		testUrl := constant.DefaultTestURL

		if params.TestUrl != "" {
			testUrl = params.TestUrl
		}
		delayData.Url = testUrl
		delay, err := proxy.URLTest(ctx, testUrl, expectedStatus)
		if err != nil || delay == 0 {
			delayData.Value = -1
			data, _ := json.Marshal(delayData)
			fn(string(data))
			return false, nil
		}

		delayData.Value = int32(delay)
		data, _ := json.Marshal(delayData)
		fn(string(data))
		return false, nil
	})
}

func handleGetConnections() string {
	runLock.Lock()
	defer runLock.Unlock()
	snapshot := statistic.DefaultManager.Snapshot()
	data, err := json.Marshal(snapshot)
	if err != nil {
		logError("Error: %s", err)
		return ""
	}
	return string(data)
}

func handleCloseConnections() bool {
	runLock.Lock()
	defer runLock.Unlock()
	closeConnections()
	return true
}

func closeConnections() {
	statistic.DefaultManager.Range(func(c statistic.Tracker) bool {
		_ = c.Close()
		return true
	})
}

func handleResetConnections() bool {
	runLock.Lock()
	defer runLock.Unlock()
	resolver.ResetConnection()
	return true
}

func handleCloseConnection(connectionId string) bool {
	runLock.Lock()
	defer runLock.Unlock()
	c := statistic.DefaultManager.Get(connectionId)
	if c == nil {
		return false
	}
	_ = c.Close()
	return true
}

func handleGetExternalProviders() string {
	runLock.Lock()
	defer runLock.Unlock()
	externalProviders = getExternalProvidersRaw()
	eps := make([]ExternalProvider, 0)
	for _, p := range externalProviders {
		externalProvider, err := toExternalProvider(p)
		if err != nil {
			continue
		}
		eps = append(eps, *externalProvider)
	}
	slices.SortFunc(eps, func(a, b ExternalProvider) int {
		return cmp.Compare(a.Name, b.Name)
	})
	data, err := json.Marshal(eps)
	if err != nil {
		return ""
	}
	return string(data)
}

func handleGetExternalProvider(externalProviderName string) string {
	runLock.Lock()
	defer runLock.Unlock()
	externalProvider, exist := externalProviders[externalProviderName]
	if !exist {
		return ""
	}
	e, err := toExternalProvider(externalProvider)
	if err != nil {
		return ""
	}
	data, err := json.Marshal(e)
	if err != nil {
		return ""
	}
	return string(data)
}

func handleUpdateGeoData(geoType string, geoName string, fn func(value string)) {
	go func() {
		var err error
		switch geoType {
		case "MMDB":
			err = updater.UpdateMMDB()
		case "ASN":
			err = updater.UpdateASN()
		case "GEOIP":
			err = updater.UpdateGeoIp()
		case "GEOSITE":
			err = updater.UpdateGeoSite()
		default:
			fn("unsupported geo database type")
			return
		}
		if err != nil {
			fn(err.Error())
			return
		}
		fn("")
	}()
}

func handleUpdateExternalProvider(providerName string, fn func(value string)) {
	go func() {
		runLock.Lock()
		externalProvider, exist := externalProviders[providerName]
		home := constant.Path.HomeDir()
		runLock.Unlock()
		if !exist {
			fn("external provider is not exist")
			return
		}
		if isPrivilegedProcess() {
			if info, err := toExternalProvider(externalProvider); err == nil && info.Path != "" {
				if scopeErr := validatePrivilegedProviderPath(home, info.Path); scopeErr != nil {
					fn(scopeErr.Error())
					return
				}
			}
		}
		err := externalProvider.Update()
		if err != nil {
			fn(err.Error())
			return
		}
		if isPrivilegedProcess() {
			if info, err := toExternalProvider(externalProvider); err == nil && info.Path != "" {
				if scopeErr := validatePrivilegedProviderPath(home, info.Path); scopeErr != nil {
					fn(scopeErr.Error())
					return
				}
			}
		}
		fn("")
	}()
}

func handleSideLoadExternalProvider(providerName string, data []byte, fn func(value string)) {
	go func() {
		if len(data) > maxProfileConfigBytes {
			fn(fmt.Sprintf("external provider payload exceeds %d MB limit", maxProfileConfigBytes/(1024*1024)))
			return
		}
		runLock.Lock()
		defer runLock.Unlock()
		externalProvider, exist := externalProviders[providerName]
		if !exist {
			fn("external provider is not exist")
			return
		}
		if isPrivilegedProcess() {
			info, err := toExternalProvider(externalProvider)
			if err != nil || info.Path == "" {
				fn("invalid external provider path")
				return
			}
			if scopeErr := validatePrivilegedProviderPath(constant.Path.HomeDir(), info.Path); scopeErr != nil {
				fn(scopeErr.Error())
				return
			}
		}
		err := sideUpdateExternalProvider(externalProvider, data)
		if err != nil {
			fn(err.Error())
			return
		}
		fn("")
	}()
}

func handleSuspend(suspended bool) bool {
	if suspended {
		tunnel.OnSuspend()
	} else {
		tunnel.OnRunning()
	}
	return true
}

func handleStartLog() {
	logMu.Lock()
	if logSubscriber != nil {
		log.UnSubscribe(logSubscriber)
		logSubscriber = nil
	}
	sub := log.Subscribe()
	logSubscriber = sub
	userLogActive.Store(true)
	logMu.Unlock()

	go func(ch observable.Subscription[log.Event]) {
		for logData := range ch {
			if logData.LogLevel < log.Level() {
				continue
			}
			if shouldThrottleTunAutoDetectLog(logData) {
				continue
			}
			sendMessage(Message{
				Type: LogMessage,
				Data: logData,
			})
		}
	}(sub)
}

func handleStopLog() {
	logMu.Lock()
	defer logMu.Unlock()
	userLogActive.Store(false)
	if logSubscriber != nil {
		log.UnSubscribe(logSubscriber)
		logSubscriber = nil
	}
}

func handleGetCountryCode(ip string, fn func(value string)) {
	go func() {
		runLock.Lock()
		defer runLock.Unlock()
		codes := mmdb.IPInstance().LookupCode(net.ParseIP(ip))
		if len(codes) == 0 {
			fn("")
			return
		}
		fn(codes[0])
	}()
}

func handleGetMemory(fn func(value string)) {
	go func() {
		fn(strconv.FormatUint(statistic.DefaultManager.Memory(), 10))
	}()
}

func handleGetConfig(path string) (*config.RawConfig, error) {
	bytes, err := readConfigScoped(path)
	if err != nil {
		return nil, err
	}
	prof, err := parseProfileConfigBytes(bytes)
	if err != nil {
		return nil, err
	}
	return prof, nil
}

func handleCrash() {
	panic("handle invoke crash")
}

func handleUpdateConfig(bytes []byte) string {
	var params = &UpdateParams{}
	err := json.Unmarshal(bytes, params)
	if err != nil {
		return err.Error()
	}
	if err := updateConfig(params); err != nil {
		return err.Error()
	}
	return ""
}

func handleDelFile(path string, result ActionResult) {
	go func() {
		runLock.Lock()
		defer runLock.Unlock()
		if !isInit.Load() {
			result.success("not initialized")
			return
		}
		if err := removeAppData(constant.Path.HomeDir(), path); err != nil {
			result.success(err.Error())
			return
		}
		result.success("")
	}()
}

func handleSetupConfig(bytes []byte) string {
	if !isInit.Load() {
		return "not initialized"
	}
	var params = defaultSetupParams()
	err := UnmarshalJson(bytes, params)
	if err != nil {
		logError("unmarshalRawConfig error %v", err)
		return err.Error()
	}
	err = applyConfig(params)
	if err != nil {
		return err.Error()
	}
	return ""
}

func init() {
	route.SetEmbedMode(true)
	adapter.UrlTestHook = func(url string, name string, delay uint16) {
		delayData := &Delay{
			Url:  url,
			Name: name,
		}
		if delay == 0 {
			delayData.Value = -1
		} else {
			delayData.Value = int32(delay)
		}
		sendMessage(Message{
			Type: DelayMessage,
			Data: delayData,
		})
	}
	statistic.DefaultRequestNotify = func(c statistic.Tracker) {
		if !isInit.Load() {
			return
		}
		// Rate-limit per-connection UI telemetry frames during heavy TUN bursts
		// (e.g. macOS wake-from-sleep) to <= 80 frames/sec so IPC stays featherlight.
		nowSec := time.Now().Unix()
		prevSec := reqWindowSec.Load()
		if prevSec != nowSec {
			if reqWindowSec.CompareAndSwap(prevSec, nowSec) {
				reqWindowCount.Store(0)
			}
		}
		if reqWindowCount.Add(1) > 80 {
			return
		}
		sendMessage(Message{
			Type: RequestMessage,
			Data: c,
		})
	}
	executor.DefaultProviderLoadedHook = func(providerName string) {
		sendMessage(Message{
			Type: LoadedMessage,
			Data: providerName,
		})
	}
	diagSub := log.Subscribe()
	go func() {
		for logData := range diagSub {
			if !isInit.Load() || userLogActive.Load() {
				continue
			}
			if shouldThrottleTunAutoDetectLog(logData) {
				continue
			}
			isCritical := logData.LogLevel >= log.WARNING ||
				strings.Contains(logData.Payload, "[TUN]") ||
				strings.Contains(logData.Payload, "Start TUN") ||
				strings.Contains(logData.Payload, "[PRIV-AUTH]")
			if !isCritical {
				continue
			}
			sendMessage(Message{
				Type: LogMessage,
				Data: logData,
			})
		}
	}()
}
