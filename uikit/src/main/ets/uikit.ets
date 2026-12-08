import avenginekitImpl from '@wfc/avenginekit';
import avenginekit from '@wfc/avenginekit/src/main/ets/wfc/av/engine/avenginekit';
// import VideoProfile from '@wfc/avenginekit/src/main/ets/wfc/av/engine/videoProfile';
import AVEngineCallbackImpl from './avengineCallbackImpl';
import { common } from '@kit.AbilityKit';
import wfc from '@wfc/client/src/main/ets/wfc/client/wfc';
import CollectionMessageContent from '@wfc/client/src/main/ets/wfc/messages/CollectionMessageContent';

import archiveServer from './api/archiveServer';
import { fontSizeManager } from './common/design/Tokens';
import { voicePlayModeManager } from './pages/conversation/audio/VoicePlayModeManager';
import { pttManager } from './pages/conversation/ptt/PttManager';

export { archiveServer };

export class UIKit {
    bundleName = ''
    entryAbilityName = ''
    mainNavPathStack: NavPathStack = new NavPathStack()

    init(context: common.UIAbilityContext) {
        this.bundleName = context.abilityInfo.bundleName
        this.entryAbilityName = context.abilityInfo.name
        fontSizeManager.init(context.getApplicationContext())
        voicePlayModeManager.init(context.getApplicationContext())
        // 对讲：开关打开时初始化对讲 SDK，之后在任意界面都能收听别人的对讲
        pttManager.init(context)
        avenginekitImpl.setup(context, new AVEngineCallbackImpl(context, this.mainNavPathStack));
        //本部署采用「音视频单端口化」：janus 在内网，客户端必须经 TURN(3478) 中继，不直连 janus 的 UDP 端口
        //仅高级版音视频 SDK 有效（avenginekit.har-conference）
        avenginekit.FORCE_RELAY = true;
        avenginekit.SCREEN_SHARING_REPLACE_MODE = true;
        // 仅高级版音视频 SDK 支持
        // avenginekit.VIDEO_PROFILE = VideoProfile.VP360P_8;
    }

    isSupportConference(): boolean {
        return avenginekitImpl.isSupportConference()
    }
}

const self = new UIKit()

export default self