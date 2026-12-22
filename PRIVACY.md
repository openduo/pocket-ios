# Privacy Policy — DuoDuo Pocket (多多随身)

Effective 2026-12-22.

DuoDuo Pocket is a client for a DuoDuo assistant that **you run yourself**. OpenDuo runs one
service for this app, the push relay described below, and it cannot read your messages.

## What the app sends, and where

| Data | Where it goes | Why |
|---|---|---|
| Messages, voice recordings, photos, videos and files you send. A photo, video or file can hold other details, such as where it was taken, and these are sent with it | Only to the DuoDuo channel you configure, over your own Tailscale network | So your assistant can answer |
| Microphone audio in ambient mode | Only to that channel, while ambient mode is on | Ambient conversation |
| Camera video in ambient mode | Only to that channel, while ambient mode is on, the app is in front, the room asks for it, and the phone stands (half-folded, or closed on its side on a stand) or you turned 摄像头 (Camera) on. The phone keeps no recording | So your assistant can see you and the room |
| The name of a place you arrived at (for example a building and its district and city), the arrival time, and the previous such place | Only to that channel, with your next message or ambient session, and only if you turned on 让多多知道我到了哪 (Let DuoDuo know where I've arrived) in Settings; off by default. This feature never sends coordinates | So your assistant knows roughly where you are |
| Tailscale sign-in and device identity | Tailscale, under Tailscale's own privacy policy | To join your tailnet |
| The phone's Apple push address (device token) | The OpenDuo push relay, and through it Apple Push Notification service, only when your channel offers push | So DuoDuo's answers reach you while the app is not running |

The app has no analytics, advertising, tracking or crash reporting, and no OpenDuo account.
The embedded Tailscale node is configured not to upload its logs.

## Push notifications

While the app is not running, your channel sends DuoDuo's answers to the phone through the OpenDuo
push relay (pocket-push.openduo.app), which holds the app's Apple push key. Before anything leaves
your channel it is encrypted with a key made on your phone and shared only with your channel.

- At registration the relay sees the phone's IP address and its Apple push address.
- For each push it sees your channel's IP address, the time, and an encrypted message of one fixed
  size. It cannot read the text, your room or which messages it answers.
- It stores nothing and keeps no request logs. Apple delivers the notification under its own
  privacy policy.
- Your channel's operator can turn push off; unpairing the phone on the channel stops it.

## What stays on the phone

The conversation cache, settings, Passport pairing and diagnostic logs are kept on the device. The app
sends none of them anywhere; logs, and a message you share as text or an image, leave it only when
you share them yourself. Logs are deleted after 7 days.

If you back up the phone to iCloud or a computer, the backup includes the settings (with the last
places you arrived at, if you turned that on), the text of the latest answer, which sessions you
opened and when they were last active, the Passport pairing and the logs. It does not include
the conversation cache or the Tailscale sign-in: on a new phone you sign in to Tailscale and pair
again, and the conversation loads from your channel.

Deleting the app deletes all of this except its credentials: iOS keeps the device token and the push
key in the phone's Keychain. To end this phone's access, revoke the device on your channel and remove
its node, duoduo-pocket, in the Tailscale admin console.

In try-it mode (先体验) nothing is sent anywhere; its messages, recordings and files are deleted
when you exit.

## Permissions

- Microphone: hold-to-talk, ambient mode, and the sound of a video you record to attach.
- Bluetooth: the optional Passport accessory.
- Camera: taking a photo or a video to attach, scanning a pairing QR code, and the ambient-mode video above.
- Photos: only when you attach a picture or a video. When you save a shared image to your photos, iOS
  asks for permission to add it; that permission cannot read your other photos.
- Location, while using the app: centring the map when you send a location in the chat.
- Location, always: only for 让多多知道我到了哪 (off by default). iOS tells the app when you have
  arrived somewhere and stayed; the phone turns the spot into a place name with Apple's map
  service and keeps only that name, its area and the arrival time. Turning the setting off stops
  it and deletes the stored places.
- Local network: the Tailscale node looks for a direct path to your own devices.
- Notifications, asked when you first turn on ambient mode or open the app: DuoDuo's answers that
  arrive while the app is not in front, and one local notice when a call or other audio stopped
  ambient mode while the app was in the background.

## Your server

What your DuoDuo deployment stores is under your control and its configuration; this app does not
change it.

## Contact

Questions: <https://github.com/openduo/pocket-ios/issues>

---

# 隐私政策 — 多多随身

生效日期：2026-12-22。

多多随身是**你自己部署的**多多助手的客户端。OpenDuo 只为这个 App 运营一项服务，即下面说明的推送中转，它读不到你的消息。

## App 发送什么、发到哪里

| 数据 | 去向 | 用途 |
|---|---|---|
| 你发送的消息、录音、照片、视频和文件。照片、视频和文件里可能带有拍摄地点等信息，会一起发送 | 只发到你设置的多多频道，经过你自己的 Tailscale 网络 | 让你的助手回答 |
| 环境模式下的麦克风声音 | 只在环境模式开启时发到这个频道 | 环境模式对话 |
| 环境模式下的摄像头画面 | 只发到这个频道；只在环境模式开启、App 在前台、房间请求画面，并且手机立着（半折，或合上侧放在支架上）或你打开了「摄像头」时发送。手机不保存录像 | 让你的助手看到你和房间里的情况 |
| 你到达的地点名称（例如一栋楼和它所在的区、城市）、到达时间，以及上一个这样的地点 | 只在你在设置里打开「让多多知道我到了哪」后（默认关闭），随你的下一条消息或环境模式会话发到这个频道；这项功能从不发送坐标 | 让你的助手大致知道你在哪 |
| Tailscale 登录和设备身份 | Tailscale，适用 Tailscale 自己的隐私政策 | 加入你的 tailnet |
| 手机的 Apple 推送地址（device token） | OpenDuo 推送中转，再经它到 Apple 推送服务；只在你的频道提供推送时 | App 没在运行时也能收到多多的回答 |

App 没有统计、广告、追踪和崩溃上报，也没有 OpenDuo 账号。内置的 Tailscale 节点设置为不上传日志。

## 推送通知

App 没在运行时，你的频道经 OpenDuo 推送中转（pocket-push.openduo.app）把多多的回答发到手机，中转持有这个 App 的 Apple 推送密钥。内容离开频道之前，已用手机生成、只与你的频道共享的密钥加密。

- 登记推送时，中转能看到手机的 IP 地址和它的 Apple 推送地址。
- 每次推送，中转能看到你频道的 IP 地址、时间，以及一段固定长度的密文；它读不到文字、房间，也不知道回答的是哪条消息。
- 中转不保存任何数据，也不记录请求日志。通知由 Apple 投递，适用 Apple 自己的隐私政策。
- 频道的运营者可以关闭推送；在频道上取消这部手机的配对，推送随即停止。

## 留在手机上的数据

对话缓存、设置、Passport 配对和诊断日志保存在手机上，App 不会把它们发到任何地方；只有你主动分享时，日志，以及分享成文字或图片的消息，才会离开手机。日志保留 7 天，过期自动删除。

如果你把手机备份到 iCloud 或电脑，备份里包含设置（如果打开了「让多多知道我到了哪」，也包括最近到达的地点）、最新一条回答的文字、你打开过哪些会话及其最近活动时间、Passport 配对和日志，不包含对话缓存和 Tailscale 登录信息。换新手机后，需要重新登录 Tailscale 并重新配对，对话记录会从你的频道重新下载。

删除 App 会删除以上全部数据，但凭证除外：iOS 会把设备令牌和推送密钥留在手机的钥匙串里。要取消这部手机的访问权限，请在你的频道上撤销这台设备，并在 Tailscale 管理后台移除节点 duoduo-pocket。

体验模式（先体验）不向任何地方发送数据，退出时删除其中的消息、录音和文件。

## 权限

- 麦克风：按住说话、环境模式，以及录制要添加的视频时的声音。
- 蓝牙：可选配件 Passport。
- 相机：拍照或录像添加到对话、扫描配对二维码，以及上面说的环境模式摄像头画面。
- 照片：只在你添加图片或视频时使用。把分享的图片存到相册时，iOS 会请求添加权限；这个权限不能读取其他照片。
- 使用 App 期间的定位：在对话中发送位置时把地图移到你所在的地方。
- 始终定位：只用于「让多多知道我到了哪」（默认关闭）。iOS 在你到达某处并停留时通知 App；手机用 Apple 的地图服务把这个位置换成地名，只保存地名、所在区域和到达时间。关闭这个设置会停止使用定位并删除保存的地点。
- 本地网络：Tailscale 节点寻找到你自己设备的直连路径。
- 通知：第一次打开环境模式或打开 App 时请求。用于 App 不在前台时收到的多多回答，以及 App 在后台、来电或其他声音中断了环境模式时的一条本地通知。

## 你的服务器

你的多多部署保存什么，由你和你的配置决定，这个 App 不会改变它。

## 联系

问题反馈：<https://github.com/openduo/pocket-ios/issues>
