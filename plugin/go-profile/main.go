package main

import (
	"fmt"
	"math"
	"strconv"
	"strings"

	tb "zytb/tb"
	"zytb/tb/ui"
)

func main() {
	tb.Run(tb.App{
		Static: func(registry *tb.Registry) {
			registry.Page("profile", "个人信息", "person", ProfilePage)
			registry.ActionWithOptions(
				"profile", "Homepage:UserCard", "个人信息", "person", "profile",
				-1000, true,
			)
		},
	})
}

type profileState struct {
	ctx     *tb.Ctx
	profile map[string]any
	err     string

	editing          bool
	busy             bool
	saved            bool
	surname          string
	name             string
	pendingPicture   string
	hasPendingAvatar bool
	editSession      int

	slot         *tb.Node
	body         *tb.Node
	editButton   *tb.Node
	cancelButton *tb.Node
}

func ProfilePage(ctx *tb.Ctx) *tb.Node {
	s := &profileState{ctx: ctx}
	s.load()

	editButton := ui.IconButton("edit", func(c *tb.Ctx) { s.onEditPress() }, tb.Props{"tooltip": "编辑"})
	cancelButton := ui.IconButton("close", func(c *tb.Ctx) { s.onCancelPress() }, tb.Props{"tooltip": "取消", "disabled": true})
	refreshButton := ui.IconButton("refresh", func(c *tb.Ctx) { s.onRefreshPress() }, tb.Props{"tooltip": "刷新"})
	s.editButton = editButton
	s.cancelButton = cancelButton

	appBar := ui.AppBar("个人信息", cancelButton, editButton, refreshButton)
	slot := ui.Container(tb.Props{})
	s.slot = slot
	s.body = s.buildBody()
	slot.Add(s.body)
	s.syncButtons()
	return tb.New("Scaffold", tb.Props{"appBar": appBar}, slot)
}

func (s *profileState) load() {
	saved := s.profile
	if saved != nil {
		s.editSession++
	}
	profile, err := s.ctx.Profile().Get()
	if err != nil {
		s.profile = nil
		s.err = err.Error()
		s.editing = false
		s.busy = false
		s.saved = false
		return
	}
	s.profile = profile
	s.err = ""
	s.editing = false
	s.busy = false
	s.saved = false
	s.surname = text(profile["surname"])
	s.name = text(profile["name"])
	s.pendingPicture = ""
	s.hasPendingAvatar = false
}

func (s *profileState) syncButtons() {
	if s.editButton == nil || s.cancelButton == nil {
		return
	}
	if s.editing {
		s.editButton.Set("icon", "check").Set("tooltip", "保存")
		s.cancelButton.Set("disabled", s.busy)
	} else {
		s.editButton.Set("icon", "edit").Set("tooltip", "编辑")
		s.cancelButton.Set("disabled", true)
	}
	s.editButton.Set("disabled", s.busy)
}

func (s *profileState) rebuild() {
	if s.body != nil {
		s.body.Remove()
	}
	s.body = s.buildBody()
	s.slot.Add(s.body)
	s.syncButtons()
}

func (s *profileState) onEditPress() {
	if s.busy {
		return
	}
	if s.editing {
		s.save()
		return
	}
	if s.profile == nil {
		return
	}
	s.editing = true
	s.saved = false
	s.editSession++
	s.surname = text(s.profile["surname"])
	s.name = text(s.profile["name"])
	s.pendingPicture = ""
	s.hasPendingAvatar = false
	s.rebuild()
}

func (s *profileState) onCancelPress() {
	if s.busy {
		return
	}
	s.editing = false
	s.saved = false
	s.pendingPicture = ""
	s.hasPendingAvatar = false
	if s.profile != nil {
		s.surname = text(s.profile["surname"])
		s.name = text(s.profile["name"])
	}
	s.rebuild()
}

func (s *profileState) onRefreshPress() {
	if s.busy {
		return
	}
	s.editing = false
	s.saved = false
	s.pendingPicture = ""
	s.hasPendingAvatar = false
	s.editSession++
	s.load()
	s.rebuild()
}

func (s *profileState) save() {
	if s.busy {
		return
	}
	s.busy = true
	s.syncButtons()
	picture := ""
	if s.profile != nil {
		picture = text(s.profile["pictrue"])
		if picture == "" {
			picture = text(s.profile["picture"])
		}
	}
	if s.hasPendingAvatar {
		picture = s.pendingPicture
	}
	result, err := s.ctx.Profile().Update(map[string]any{
		"surname": strings.TrimSpace(s.surname),
		"name":    strings.TrimSpace(s.name),
		"picture": picture,
	})
	s.busy = false
	if err != nil {
		_ = s.ctx.Toast("保存失败：" + err.Error())
		s.rebuild()
		return
	}
	if updated, ok := result["profile"].(map[string]any); ok && updated != nil {
		s.profile = updated
	} else if s.profile != nil {
		s.profile["surname"] = strings.TrimSpace(s.surname)
		s.profile["name"] = strings.TrimSpace(s.name)
		s.profile["pictrue"] = picture
		s.profile["picture"] = picture
		s.profile["pictureUrl"] = picture
	}
	s.surname = text(s.profile["surname"])
	s.name = text(s.profile["name"])
	s.editing = false
	s.saved = true
	s.pendingPicture = ""
	s.hasPendingAvatar = false
	_ = s.ctx.Toast("个人信息已保存")
	s.rebuild()
}

func (s *profileState) changeAvatar() {
	if s.busy || !s.editing {
		return
	}
	s.busy = true
	s.syncButtons()
	result, err := s.ctx.Profile().UploadAvatar()
	s.busy = false
	if err != nil {
		_ = s.ctx.Toast("上传失败：" + err.Error())
		s.rebuild()
		return
	}
	if cancelled, _ := result["cancelled"].(bool); cancelled {
		s.rebuild()
		return
	}
	picture := text(result["picture"])
	if picture == "" {
		_ = s.ctx.Toast("宿主没有返回头像地址")
		s.rebuild()
		return
	}
	s.pendingPicture = picture
	s.hasPendingAvatar = true
	_ = s.ctx.Toast("头像上传成功，保存后生效")
	s.rebuild()
}

func (s *profileState) buildBody() *tb.Node {
	if s.err != "" || s.profile == nil {
		message := s.err
		if message == "" {
			message = "没有拿到个人信息"
		}
		return ui.Center(
			ui.Padding(24, ui.Column(
				tb.Props{"mainAxisSize": "min", "gap": 12, "crossAxisAlignment": "center"},
				ui.Icon("error", tb.Props{"size": 42, "color": "error"}),
				ui.Text(message, tb.Props{"textAlign": "center"}),
				ui.FilledButton("重新加载", func(c *tb.Ctx) {
					s.editSession++
					s.load()
					s.rebuild()
				}),
			)),
		)
	}

	profile := s.profile
	fullName := strings.TrimSpace(text(profile["surname"]) + text(profile["name"]))
	displayName := fullName
	if displayName == "" {
		displayName = text(profile["userName"])
	}
	if displayName == "" {
		displayName = s.ctx.HostString("displayName")
	}
	if displayName == "" {
		displayName = "未命名"
	}

	picture := text(profile["pictureUrl"])
	if picture == "" {
		picture = text(profile["pictrue"])
	}
	if s.editing && s.hasPendingAvatar {
		picture = s.pendingPicture
	}

	var avatarChild *tb.Node
	if picture != "" {
		avatarChild = ui.ClipRRect(42, ui.Image(picture, tb.Props{
			"width": 84, "height": 84, "fit": "cover",
		}))
	} else {
		initial := "未"
		if runes := []rune(displayName); len(runes) > 0 {
			initial = string(runes[0])
		}
		avatarChild = ui.Text(initial, tb.Props{"fontSize": 32, "color": "onSurfaceVariant"})
	}
	avatar := ui.Container(tb.Props{
		"width": 84, "height": 84, "borderRadius": 42,
		"color": "surfaceContainerHighest", "alignment": "center",
	}, avatarChild)
	if s.editing {
		avatar = ui.GestureDetector(func(c *tb.Ctx) { s.changeAvatar() }, avatar)
	}

	headerChildren := []*tb.Node{}
	if s.editing {
		surnameField := ui.TextField(tb.Props{
			"label": "姓", "hint": "姓", "value": s.surname,
		}, func(c *tb.Ctx, value string) { s.surname = value }, nil).
			Key(fmt.Sprintf("surname-%d", s.editSession))
		nameField := ui.TextField(tb.Props{
			"label": "名", "hint": "名", "value": s.name,
		}, func(c *tb.Ctx, value string) { s.name = value }, nil).
			Key(fmt.Sprintf("name-%d", s.editSession))
		headerChildren = append(headerChildren, ui.Row(
			tb.Props{"gap": 8},
			ui.SizedBox(72, -1, surnameField),
			ui.Expanded(nameField),
		))
	} else {
		headerChildren = append(headerChildren, ui.Text(displayName, tb.Props{"fontSize": 24}))
	}
	headerChildren = append(headerChildren, ui.Text(filled(profile["number"])))
	if school := s.ctx.HostString("schoolName"); school != "" {
		headerChildren = append(headerChildren, ui.Text(school, tb.Props{"fontSize": 12}))
	}
	if s.editing {
		headerChildren = append(headerChildren, ui.Text(
			"点击头像更换，保存后生效",
			tb.Props{"fontSize": 12, "color": "onSurfaceVariant"},
		))
	}
	if s.busy {
		headerChildren = append(headerChildren, ui.Text("正在处理…", tb.Props{"fontSize": 12}))
	}
	if s.saved && !s.editing {
		headerChildren = append(headerChildren, ui.Text("个人信息已保存", tb.Props{"fontSize": 12}))
	}

	header := ui.Card(
		tb.Props{"padding": 20, "margin": []int{8, 8, 8, 12}},
		ui.Row(
			tb.Props{"gap": 16},
			avatar,
			ui.Expanded(ui.Column(
				tb.Props{"crossAxisAlignment": "start", "gap": 2},
				headerChildren...,
			)),
		),
	)

	rows := [][2]any{
		{"用户名", profile["userName"]},
		{"学号", profile["number"]},
		{"姓名", fullName},
		{"性别", genderLabel(profile["gender"])},
		{"入学年份", profile["enterSchoolYear"]},
		{"年级", profile["gradeName"]},
		{"入学年级 ID", profile["enterSchoolYearGradeId"]},
		{"班级", profile["className"]},
		{"班级 ID", profile["classId"]},
		{"证件类型", profile["credentialsType"]},
		{"证件号码", profile["idNumber"]},
		{"出生日期", profile["brithDay"]},
		{"籍贯", profile["birthplace"]},
		{"民族", profile["nation"]},
		{"家庭住址", profile["homeAddress"]},
		{"手机号", profile["mobile"]},
		{"联系电话", profile["telephone"]},
		{"学籍状态", firstValue(profile, "schoolRollStatus", "schoolRollState")},
		{"账号状态", profile["state"]},
	}
	rowNodes := make([]*tb.Node, 0, len(rows)*2)
	for index, row := range rows {
		rowNodes = append(rowNodes, ui.ListTile(tb.Props{
			"dense":    true,
			"title":    row[0],
			"trailing": filled(row[1]),
		}))
		if index != len(rows)-1 {
			rowNodes = append(rowNodes, ui.Divider(tb.Props{"height": 1, "thickness": 1}))
		}
	}
	details := ui.Card(
		tb.Props{"padding": 0, "margin": []int{8, 0, 8, 0}},
		ui.Column(tb.Props{}, rowNodes...),
	)

	return ui.Center(
		ui.Container(
			tb.Props{"maxWidth": 760},
			ui.ListView(tb.Props{"padding": []int{12, 12, 12, 32}}, header, details),
		),
	)
}

func firstValue(values map[string]any, keys ...string) any {
	for _, key := range keys {
		if value, ok := values[key]; ok && value != nil && text(value) != "" {
			return value
		}
	}
	return nil
}

func genderLabel(value any) string {
	switch text(value) {
	case "1":
		return "男"
	case "2":
		return "女"
	default:
		return "未填写"
	}
}

func text(value any) string {
	if value == nil {
		return ""
	}
	switch typed := value.(type) {
	case string:
		return typed
	case float64:
		if math.IsNaN(typed) || math.IsInf(typed, 0) {
			return ""
		}
		if typed == math.Trunc(typed) {
			return strconv.FormatInt(int64(typed), 10)
		}
		return strconv.FormatFloat(typed, 'f', -1, 64)
	case float32:
		return strconv.FormatFloat(float64(typed), 'f', -1, 32)
	case int:
		return strconv.Itoa(typed)
	case int64:
		return strconv.FormatInt(typed, 10)
	case bool:
		return strconv.FormatBool(typed)
	default:
		return fmt.Sprint(typed)
	}
}

func filled(value any) string {
	textValue := strings.TrimSpace(text(value))
	if textValue == "" {
		return "未填写"
	}
	return textValue
}
