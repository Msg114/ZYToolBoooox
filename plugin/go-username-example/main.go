package main

import (
	"encoding/json"
	"fmt"
	"strings"

	tb "zytb/tb"
	"zytb/tb/ui"
)

func main() {
	tb.Run(tb.App{
		Static: func(registry *tb.Registry) {
			registry.Page("home", "获取用户名", "person", Home)
			registry.ActionWithOptions(
				"get-username", "Homepage:Menu", "获取用户名", "person", "home",
				10, false,
			)
		},
	})
}

func Home(ctx *tb.Ctx) *tb.Node {
	status := ui.Text("尚未请求", tb.Props{"textAlign": "center"})
	button := ui.ElevatedButton("获取用户名", nil)

	load := func(c *tb.Ctx) {
		button.SetEnabled(false).Set("label", "请求中……")
		status.SetText("正在请求用户信息……")
		response, err := c.HTTP(tb.HTTPRequest{
			Method:         "GET",
			Path:           "/api/services/app/User/GetInfoAsync",
			TimeoutSeconds: 20,
		})
		if err != nil {
			status.SetText("请求失败：" + err.Error())
			button.SetEnabled(true).Set("label", "获取用户名")
			return
		}
		if response.Status < 200 || response.Status >= 300 {
			status.SetText(fmt.Sprintf("接口返回 HTTP %d", response.Status))
			button.SetEnabled(true).Set("label", "获取用户名")
			return
		}
		root := map[string]any{}
		if decoded, ok := response.JSON.(map[string]any); ok {
			root = decoded
		} else if response.Body != "" {
			_ = json.Unmarshal([]byte(response.Body), &root)
		}
		result, _ := root["result"].(map[string]any)
		userName, _ := result["userName"].(string)
		if strings.TrimSpace(userName) == "" {
			status.SetText("接口未返回 userName")
		} else {
			status.SetText(userName)
		}
		button.SetEnabled(true).Set("label", "获取用户名")
	}
	button.On("press", load)

	return tb.New(
		"Scaffold",
		tb.Props{"appBar": ui.AppBar("获取用户名")},
		ui.Center(ui.Padding(24, ui.Column(
			tb.Props{"mainAxisSize": "min", "gap": 12, "crossAxisAlignment": "center"},
			ui.Text(
				"点击按钮调用 User/GetInfoAsync，读取 result.userName。",
				tb.Props{"textAlign": "center"},
			),
			ui.SizedBox(-1, 4),
			ui.Text("当前用户名 / 请求状态"),
			status,
			ui.SizedBox(-1, 8),
			button,
		))),
	)
}
