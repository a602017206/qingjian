import Foundation

// 界面、菜单、权限说明和错误消息共用字典。
enum Words {
    private static let simplified = [
        "imageText":"图片文字识别", "indexImageText":"识别图片文字并加入搜索",
        "indexImageTextHint":"在本机识别新图片和历史图片，并保存可搜索的文字。关闭后清除索引，仍可手动提取。",
        "searchShort":"搜索","permanent":"永久保留", "clipboardTab":"剪贴板", "newBoard":"新建标签", "untitled":"未命名", "editBoard":"编辑标签",
        "deleteBoard":"删除标签", "deleteBoardHint":"仅保存在此标签的内容也会删除。其他标签和剪贴板里的内容不受影响。",
        "addToBoard":"固定到标签", "addedToBoard":"已固定到标签，将永久保留", "boardRemoved":"已从当前标签移除",
        "historyRemoved":"已从剪贴板历史删除", "removeHere":"从当前标签移除", "rename":"重命名",
        "boardHint":"标签内的内容永久保留。删除卡片只影响当前标签。",
        "emptyBoard":"从剪贴板拖动卡片到标签，或右键选择「固定到标签」。",
        "newBoardDrag":"新建标签，也可拖入卡片创建", "newBoardHint":"保存后，所选卡片会永久保留在新标签中。",
        "dropFailed":"未能接收卡片，请再拖一次。", "dragBoard":"拖到标签永久保留，拖到「＋」新建标签", "editLimit":"标签名称最多 40 字，卡片名称最多 80 字。",
        "yellow":"黄色","red":"红色","blue":"蓝色","green":"绿色","purple":"紫色","orange":"橙色","pink":"粉色","teal":"青色",
        "dragFile":"拖到标签或「＋」收藏，也可拖到支持的应用中",
        "organize":"命名与置顶分组", "group":"置顶分组", "groups":"全部分组", "alias":"显示名称",
        "groupHint":"输入新分组或选择已有分组，留空可移出分组", "aliasHint":"留空显示原内容", "pinHint":"保存后将置顶所选项目。分组和名称仅用于查找，不改变原文件或粘贴内容。",
        "editCopy":"编辑后复制", "ocr":"提取图片文字", "ocrBusy":"正在本机识别文字…", "ocrFailed":"没有识别出文字，请换一张清晰的图片。", "temporary":"本次按纯文本复制，原记录保持不变。", "join":"合并与编辑", "plainKeys":"复制纯文本", "lengthLimit":"分组最多 40 个字符，名称最多 80 个字符。",
        "name":"随贴", "show":"打开随贴", "settings":"设置", "done":"完成", "quit":"退出随贴",
        "hide":"收起", "open":"打开", "cancel":"取消", "save":"保存", "edit":"编辑", "undo":"撤销",
        "cut":"剪切", "selectAll":"全选", "paste":"粘贴", "copy":"复制", "copied":"已复制，可在任意应用按 ⌘V 粘贴",
        "manualPaste":"已复制，回到目标应用按 ⌘V 粘贴。", "plain":"复制为纯文本", "send":"粘贴到",
        "use":"复制到系统剪贴板", "manual":"收集当前剪贴板", "all":"全部", "pinned":"置顶", "pin":"置顶",
        "unpin":"取消置顶", "search":"搜索内容、图片文字、文件名或来源应用", "allTypes":"全部类型", "unknown":"未知应用",
        "text":"文本", "link":"链接", "image":"图片", "video":"视频", "audio":"音频", "pdf":"PDF",
        "file":"文件", "other":"其他", "items":"项", "bytes":"字节", "files":"个文件", "selected":"已选", "view":"预览",
        "start":"开启全局记录", "stop":"停止自动记录", "pause":"暂停 15 分钟", "resume":"继续记录",
        "listening":"正在记录", "paused":"已暂停至", "off":"手动模式", "onlyManual":"仅手动收集",
        "welcome":"开始使用随贴", "welcomeIntro":"在目标应用中按", "welcomeHelp":"呼出历史，双击卡片或按回车。",
        "grantDirect":"授权直接粘贴", "enableDirect":"开启直接粘贴", "noTargetHint":"先在目标应用中呼出随贴",
        "missingTarget":"已复制。下次先点目标输入框，再用快捷键呼出随贴。",
        "missingAccess":"已复制。请在随贴设置中授权辅助功能，才能直接粘贴。",
        "directStep":"允许直接粘贴", "directReason":"让随贴在你选择卡片后，向上一个应用发送 ⌘V。macOS 需要你在「隐私与安全性 → 辅助功能」中打开随贴。",
        "accessPending":"等待系统授权", "accessRefresh":"重新检查", "accessGo":"前往系统设置", "accessLater":"可稍后在设置中开启。跳过时，需自行按 ⌘V 粘贴。",
        "accessReturn":"请在系统设置中打开随贴，再返回此处。如果仍未识别，请退出并重新打开随贴。",
        "accessDenied":"目前禁止读取。请在系统设置中允许读取剪贴板后再开启。", "recordStep":"选择如何记录",
        "recordOptIn":"自动记录新复制的内容", "recordSummary":"只保存到此 Mac，默认保留 7 天，最多 4 GB。部分敏感信息可能无法识别。系统询问时，请按需允许读取剪贴板。",
        "manualSummary":"关闭自动记录时，仅在你点击收集按钮时读取当前剪贴板。",
        "readyDirect":"已就绪，回车或双击即可直接粘贴。", "finishSetup":"完成设置", "skipDirect":"暂不授权，继续使用",
        "welcomeConflict":"快捷键被占用，可从程序坞打开随贴，在设置中更换。",
        "menuBarIcon":"在菜单栏显示随贴图标",
        "dockHint":"随贴运行时会显示在程序坞中。点击图标打开随贴，右键点击可查看菜单。",
        "accessScope":"辅助功能允许控制其他应用。请只授权你信任的程序。",
        "accessAvailable":"已开启直接粘贴", "accessManual":"手动粘贴",
        "notice":"在本机保存新复制的文字、图片、视频和文件。默认保留 7 天，最多 4 GB。敏感内容可能无法全部识别，可随时暂停。",
        "empty":"还没有复制记录", "emptyInfo":"在任意应用中复制内容，再用快捷键呼出随贴。",
        "nothing":"没有匹配的记录", "emptyPins":"置顶常用项目，方便再次取用。", "readHint":"点右上角的收集按钮，保存当前剪贴板内容。",
        "reference":"含路径引用，原件移走后将无法复制", "local":"本地副本", "previewOnly":"仅显示开头，复制时保留全文",
        "remove":"删除", "clear":"清除未收藏的历史",
        "clearConfirm":"清除所有未收藏的历史及其本地副本？", "cleanup":"新设置会立即清理超时或超出容量的记录。继续保存？",
        "removeWarning":"操作无法撤销，原始文件不受影响。", "deadline":"剪贴板保留时限", "expire":"到期", "forever":"不限时间",
        "default":"跟随全局设置", "hour":"1 小时", "day":"1 天", "week":"7 天", "month":"30 天", "custom":"自定义",
        "minutes":"分钟", "capacity":"容量上限", "rules":"保留与容量", "system":"系统与快捷键", "language":"界面语言",
        "limitHint":"容量不足时先清除最早的普通历史。标签和置顶内容始终保留。", "excluded":"忽略应用",
        "chooseExcludedApps":"从应用列表选择…", "manualExcludedApps":"手动添加规则", "excludedSearch":"搜索应用名或程序标识",
        "excludedBrowse":"选择其他 .app…", "excludedLoading":"正在查找已安装的应用…", "excludedNone":"没有匹配的应用",
        "excludedSystemRule":"默认忽略", "excludedUnavailableApp":"未找到安装位置", "excludedInvalidApp":"无法读取此应用的程序标识。",
        "excludedPickerHint":"列表按程序标识精确匹配。点「完成」返回设置，再点「保存」生效。",
        "excludedHint":"应用名或程序标识，用逗号分隔", "shortcut":"全局快捷键", "direct":"回车或双击时直接粘贴到上一个应用",
        "access":"允许辅助功能", "accessOK":"辅助功能已授权", "accessHint":"直接粘贴需授权。只复制到系统剪贴板无需授权。",
        "privacy":"仅保存在此 Mac。保密标记和部分密码管理器会自动忽略。", "badSettings":"时限需为 1 至 5256000 分钟，容量需为 1 至 102400 MB。",
        "simple":"简体中文", "traditional":"繁體中文", "keyBusy":"快捷键已被占用，请在设置中更换组合。", "picked":"已收集",
        "loading":"正在保存到本机…", "keys":"← → 选择   空格预览   ⌘ 点选多项   双击或 ↵ 使用   ⌫ 删除",
        "denied":"系统已禁止读取，请在系统设置中允许随贴读取剪贴板。",
        "login":"登录时自动启动随贴", "loginApproval":"在系统设置中允许登录项", "loginFail":"无法更改登录项，请将随贴放入“应用程序”后重试。",
        "unavailable":"剪贴板为空或无法读取，请检查系统粘贴权限。", "changed":"读取时内容已变化，请重新复制。",
        "missing":"副本或原文件已不可用，无法复制。", "tooLarge":"内容超过容量或单次读取限制，未保存。",
        "full":"标签或置顶内容已占满容量或条数，未保存。请手动整理或提高容量上限。", "storage":"无法读取或写入历史，请检查文件权限或剩余空间。",
        "restore":"系统剪贴板写入失败，请重试。", "privateItem":"已忽略隐私内容、排除应用或随贴自身写入的项目。",
        "duplicate":"已在历史中", "unsupported":"无法读取这种内容，请尝试从访达复制原文件。",
        "busy":"等待保存的任务过多，此次复制未记录。", "noPaste":"目标窗口已改变，内容已复制，请手动粘贴。",
        "retry":"重试", "copyError":"复制失败", "menuHelp":"左键打开随贴，右键查看菜单", "history":"剪贴历史",
        "waiting":"正在完成保存", "more":"更多操作", "byTime":"按时间清理", "filesHint":"这些文件会一起写入系统剪贴板。"
    ]
    private static let traditional: [String:String] = {
        var entries = simplified.mapValues {
            $0.applyingTransform(StringTransform("Simplified-Traditional"),reverse:false) ?? $0
        }
        for (key,value) in entries {
            entries[key] = value.replacingOccurrences(of:"剪貼板",with:"剪貼簿")
                .replacingOccurrences(of:"視頻",with:"影片").replacingOccurrences(of:"文件",with:"檔案")
                .replacingOccurrences(of:"默認",with:"預設").replacingOccurrences(of:"設置",with:"設定")
        }
        entries["simple"] = simplified["simple"]
        return entries
    }()
    static func get(_ key: String, _ useTraditional: Bool = false) -> String {
        (useTraditional ? traditional : simplified)[key] ?? key
    }
}
