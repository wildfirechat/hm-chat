import UserInfo from '@wfc/client/src/main/ets/wfc/model/userInfo'
import RobotListModal from './RobotListModal'

/**
 * 组织架构机器人列表页（宽屏/分栏时由导航栈打开）。
 * 具体列表与选中逻辑复用 RobotListModal，保持与窄屏弹层一致。
 */
@Component
export default struct RobotListPage {
    @Consume('mainNavPathStack') mainNavPathStack: NavPathStack;
    @State @Watch('onShowModalChange') showRobotListModal: boolean = true
    @State selectMode: boolean = false
    @State multiSelect: boolean = false
    @State initialSelectedUserIds: string[] = []
    onConfirm?: (users: UserInfo[]) => void
    onSingleSelect?: (user: UserInfo) => void

    aboutToAppear() {
        let params = this.mainNavPathStack.getParamByIndex(this.mainNavPathStack.size() - 1) as Record<string, Object>;
        if (params) {
            if (params['selectMode'] !== undefined) {
                this.selectMode = params['selectMode'] as boolean
            }
            if (params['multiSelect'] !== undefined) {
                this.multiSelect = params['multiSelect'] as boolean
            }
            if (params['initialSelectedUserIds'] !== undefined) {
                this.initialSelectedUserIds = params['initialSelectedUserIds'] as string[]
            }
            this.onConfirm = params['onConfirm'] as (users: UserInfo[]) => void
            this.onSingleSelect = params['onSingleSelect'] as (user: UserInfo) => void
        }
    }

    onShowModalChange() {
        if (!this.showRobotListModal) {
            this.mainNavPathStack.pop(true)
        }
    }

    build() {
        NavDestination() {
            RobotListModal({
                showRobotListModal: $showRobotListModal,
                selectMode: this.selectMode,
                multiSelect: this.multiSelect,
                // 选人模式需要弹层自带的标题栏承载「取消/确定」，浏览模式由本 NavDestination 提供标题和返回
                showNavigationTitle: this.selectMode,
                initialSelectedUserIds: this.initialSelectedUserIds,
                onConfirm: (users: UserInfo[]) => {
                    this.onConfirm?.(users)
                },
                onSingleSelect: (user: UserInfo) => {
                    this.onSingleSelect?.(user)
                }
            })
        }
        .title('机器人')
        .hideTitleBar(this.selectMode)
        .backgroundColor($r('app.color.wf_primary_background_color'))
        .width('100%')
        .height('100%')
    }
}
