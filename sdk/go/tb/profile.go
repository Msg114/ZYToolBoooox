package tb

import (
	"encoding/json"
	"errors"
	"time"
)

// ProfileAPI 访问当前登录账号的个人信息（由宿主完成签名与 OSS 上传）。
type ProfileAPI struct{ ctx *Ctx }

// Profile 返回个人信息宿主接口。
func (c *Ctx) Profile() *ProfileAPI { return &ProfileAPI{ctx: c} }

func (p *ProfileAPI) callMap(method string, args any, timeout time.Duration) (map[string]any, error) {
	raw, err := p.ctx.s.call(method, args, timeout)
	if err != nil {
		return nil, err
	}
	if len(raw) == 0 || string(raw) == "null" {
		return map[string]any{}, nil
	}
	var result map[string]any
	if err := json.Unmarshal(raw, &result); err != nil {
		return nil, err
	}
	if result == nil {
		return map[string]any{}, nil
	}
	return result, nil
}

// Get 读取当前账号的个人资料。
func (p *ProfileAPI) Get() (map[string]any, error) {
	return p.callMap("profile.get", map[string]any{}, 90*time.Second)
}

// Update 更新姓/名/头像地址，其余资料沿用当前值。
func (p *ProfileAPI) Update(fields map[string]any) (map[string]any, error) {
	if fields == nil {
		fields = map[string]any{}
	}
	return p.callMap("profile.update", fields, 90*time.Second)
}

// UploadAvatar 让宿主选择图片并上传到 OSS，返回 {"picture": url} 或 {"cancelled": true}。
func (p *ProfileAPI) UploadAvatar() (map[string]any, error) {
	raw, err := p.ctx.s.call("profile.uploadAvatar", map[string]any{}, 300*time.Second)
	if err != nil {
		return nil, err
	}
	if len(raw) == 0 || string(raw) == "null" {
		return nil, errors.New("宿主没有返回头像上传结果")
	}
	var result map[string]any
	if err := json.Unmarshal(raw, &result); err != nil {
		return nil, err
	}
	return result, nil
}
