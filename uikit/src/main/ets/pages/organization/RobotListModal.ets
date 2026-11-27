import wfc from '@wfc/client/src/main/ets/wfc/client/wfc'
import EventType from '@wfc/client/src/main/ets/wfc/client/wfcEvent'
import Conversation from '@wfc/client/src/main/ets/wfc/model/conversation'
import ConversationType from '@wfc/client/src/main/ets/wfc/model/conversationType'
import UserInfo from '@wfc/client/src/main/ets/wfc/model/userInfo'
import orgServer from '../../api/orgServer'
import Robot from '../../api/model/robot'
import { FontSize, LayoutScale, Radius, scaledSize } from '../../common/design/Tokens'
import { openConversation } from '../../util/navUtil'
import { trustedMediaSrc } from '../../util/trustedMedia'

/**
 * 组织架构机器人列表。
 *
 * 联系人入口：selectMode = false，点击机器人打开会话；
 * 选人入口：selectMode = true，multiSelect 决定单选/多选，勾选结果通过 onConfirm 回调向上返回
 * （回调参数沿用现有选人界面的 UserInfo，其 uid 即机器人 ID）。
 */
@Component
export default struct RobotListModal {
    @StorageProp('fontScale') fontScale: number = 1.0;
    @Consume('mainNavPathStack') mainNavPathStack: NavPathStack;
    @Link @Watch('onShowChange') showRobotListModal: boolean
    @State robots: Robot[] = []
    @State checkedUserIds: string[] = []
    selectMode: boolean = false
    multiSelect: boolean = false
    // 作为 NavDestination 内容且由外层提供标题栏时置 false，避免出现两条标题栏
    showNavigationTitle: boolean = true
    initialSelectedUserIds: string[] = []
    onConfirm?: (users: UserInfo[]) => void
    onSingleSelect?: (user: UserInfo) => void

    aboutToAppear() {
        this.initSelection()
        wfc.eventEmitter?.on(EventType.OrgRobotsUpdate, this.onRobotsUpdate)
    }

    aboutToDisappear(): void {
        wfc.eventEmitter?.off(EventType.OrgRobotsUpdate, this.onRobotsUpdate)
    }

    onShowChange() {
        if (this.showRobotListModal) {
            this.initSelection()
        }
    }

    onRobotsUpdate = () => {
        this.robots = orgServer.getCachedRobots()
        // 机器人列表刷新后，丢弃已经不存在的机器人选中项
        this.checkedUserIds = this.checkedUserIds.filter((robotId: string) =>
            this.robots.findIndex((robot: Robot) => robot.robotId === robotId) >= 0)
    }

    initSelection() {
        this.robots = orgServer.getCachedRobots()
        if (!this.selectMode || !this.multiSelect) {
            this.checkedUserIds = []
            return
        }
        this.checkedUserIds = this.robots
            .filter((robot: Robot) => this.initialSelectedUserIds.indexOf(robot.robotId) >= 0)
            .map((robot: Robot) => robot.robotId)
    }

    isChecked(robotId: string): boolean {
        return this.checkedUserIds.indexOf(robotId) >= 0
    }

    toggleRobot(robotId: string) {
        let index = this.checkedUserIds.indexOf(robotId)
        if (index >= 0) {
            this.checkedUserIds.splice(index, 1)
        } else {
            this.checkedUserIds.push(robotId)
        }
    }

    onClickRobot(robot: Robot) {
        if (!this.selectMode) {
            openConversation(this.mainNavPathStack, new Conversation(ConversationType.Single, robot.robotId, 0))
            return
        }
        if (this.multiSelect) {
            this.toggleRobot(robot.robotId)
            return
        }
        // 单选：按原有选人回调返回 UserInfo（uid 为机器人 ID）
        this.onSingleSelect?.(Robot.toUserInfo(robot))
        this.showRobotListModal = false
    }

    currentSelectedRobots(): UserInfo[] {
        let users: UserInfo[] = []
        this.robots.forEach((robot: Robot) => {
            if (this.isChecked(robot.robotId)) {
                users.push(Robot.toUserInfo(robot))
            }
        })
        return users
    }

    build() {
        Navigation() {
            if (this.robots.length > 0) {
                List() {
                    ForEach(this.robots, (robot: Robot) => {
                        ListItem() {
                            Row() {
                                if (this.selectMode && this.multiSelect) {
                                    Checkbox()
                                        .select(this.isChecked(robot.robotId))
                                        .responseRegion({
                                            x: 0,
                                            y: 0,
                                            width: 0,
                                            height: 0
                                        })
                                }
                                Image(trustedMediaSrc(robot.portraitUrl))
                                    .alt($r('app.media.ic_robot_colored'))
                                    .draggable(false)
                                    .width(scaledSize(40, this.fontScale))
                                    .height(scaledSize(40, this.fontScale))
                                    .borderRadius(Radius.sm)
                                    .margin({ left: 12, right: 12 })
                                Column() {
                                    Text(robot.robotName ? robot.robotName : robot.robotId)
                                        .maxLines(1)
                                        .fontSize(FontSize.sm)
                                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                                        .fontColor($r('app.color.wf_primary_text'))
                                    Text('机器人')
                                        .maxLines(1)
                                        .fontSize(FontSize.xs)
                                        .margin({ top: 2 })
                                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                                        .fontColor($r('app.color.wf_tertiary_text'))
                                }
                                .layoutWeight(1)
                                .alignItems(HorizontalAlign.Start)
                            }
                            .width('100%')
                            .constraintSize({ minHeight: scaledSize(60, this.fontScale, LayoutScale.row) })
                            .padding({ left: 12, right: 12 })
                            .onClick(() => {
                                this.onClickRobot(robot)
                            })
                            .stateStyles({
                                pressed: {
                                    .backgroundColor($r('app.color.wf_item_pressed'))
                                },
                                normal: {
                                    .backgroundColor($r('app.color.wf_background'))
                                }
                            })
                        }
                    }, (robot: Robot) => 'robot-' + robot.robotId)
                }
                .width('100%')
                .height('100%')
                .divider({
                    strokeWidth: 1,
                    startMargin: scaledSize(76, this.fontScale)
                })
            } else {
                Column() {
                    Text('暂无机器人')
                        .fontColor($r('app.color.wf_tertiary_text'))
                        .fontSize(FontSize.sm)
                }
                .width('100%')
                .height('100%')
                .justifyContent(FlexAlign.Center)
            }
        }
        .backgroundColor($r('app.color.wf_background'))
        .title('机器人')
        .titleMode(NavigationTitleMode.Mini)
        .hideBackButton(false)
        .hideTitleBar(!this.showNavigationTitle)
        .height('100%')
        .width('100%')
        .navBarPosition(NavBarPosition.Start)
        .mode(NavigationMode.Stack)
        .menus(this.NavigationMenus())
    }

    @Builder
    NavigationMenus() {
        Row() {
            if (this.selectMode) {
                Button('取消')
                    .type(ButtonType.Normal)
                    .height(32)
                    .margin({ right: 12 })
                    .fontSize(FontSize.sm)
                    .borderRadius(Radius.sm)
                    .onClick(() => {
                        this.showRobotListModal = false
                    })
                if (this.multiSelect) {
                    Button('确定')
                        .type(ButtonType.Normal)
                        .height(32)
                        .margin({ right: 20 })
                        // 允许把初始选中的机器人全部取消后点确定，从而清空机器人选择
                        .enabled(this.checkedUserIds.length > 0 || this.initialSelectedUserIds.length > 0)
                        .fontSize(FontSize.sm)
                        .borderRadius(Radius.sm)
                        .onClick(() => {
                            this.onConfirm?.(this.currentSelectedRobots())
                            this.showRobotListModal = false
                        })
                }
            }
        }
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
    }
}
