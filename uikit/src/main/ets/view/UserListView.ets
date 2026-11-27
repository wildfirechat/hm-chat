import UserInfo from '@wfc/client/src/main/ets/wfc/model/userInfo'
import wfc from '@wfc/client/src/main/ets/wfc/client/wfc'
import EventType from '@wfc/client/src/main/ets/wfc/client/wfcEvent'
import { pinyin4js } from '@ohos/pinyin4js'
import { UIUserInfo } from '../common/Types'
import BasicDataSource from '../common/BasicDataSource'
import UserItemView from './UserItemView'
import { groupUserInfos } from '../helper/asyncTaskHelper'
import { FontSize, Radius, scaledSize } from '../common/design/Tokens'
import Robot from '../api/model/robot'
import orgServer from '../api/orgServer'
import RobotListModal from '../pages/organization/RobotListModal'

@Component
export default struct UserListView {
    @StorageProp('fontScale') fontScale: number = 1.0;
    @State filteredUserInfos: UserInfo[] = []
    @State searchInputViewMaxWidth: string = '100%'
    @State robots: Robot[] = []
    @State showRobotListModal: boolean = false
    userInfos: UserInfo[] = []
    userInfoDataSource: UserInfoDataSource = new UserInfoDataSource()
    showCategory: boolean = false
    showSearchView: boolean = false
    // 单选选人界面的根层级显示「机器人」入口，进入机器人列表单选后按原有回调返回 UserInfo
    showRobotEntry: boolean = false
    onClickUser?: (userInfo: UserInfo) => void

    aboutToAppear() {
        this.filteredUserInfos = this.userInfos
        groupUserInfos(this.filteredUserInfos.map(u => u.uid), '')
            .then(userInfos => {
                this.userInfoDataSource.setUserInfos(userInfos)
            })

        if (this.showRobotEntry) {
            this.robots = orgServer.getCachedRobots()
            wfc.eventEmitter?.on(EventType.OrgRobotsUpdate, this.onOrgRobotsUpdate)
            orgServer.loadCompanyRobots()
                .then((robots: Robot[]) => {
                    this.robots = robots
                })
                .catch((err: Error) => {
                    console.error('load organization robots failed', err)
                })
        }
    }

    aboutToDisappear(): void {
        if (this.showRobotEntry) {
            wfc.eventEmitter?.off(EventType.OrgRobotsUpdate, this.onOrgRobotsUpdate)
        }
    }

    onOrgRobotsUpdate = () => {
        this.robots = orgServer.getCachedRobots()
        if (this.robots.length === 0) {
            this.showRobotListModal = false
        }
    }

    openRobotList() {
        // 单选选人界面本身可能已经是全屏弹层（PickContactModal 走 bindContentCover），
        // 再往导航栈压页会被弹层挡住，这里统一用嵌套弹层展示机器人列表
        this.showRobotListModal = true
    }

    filter(key: string) {
        key = key.trim()
        if (key) {
            this.filteredUserInfos = this.userInfos.filter((userInfo: UserInfo) => {
                // TODO
                // 优化搜索
                return userInfo.displayName.indexOf(key) >= 0
            })
        } else {
            this.filteredUserInfos = this.userInfos
        }
        groupUserInfos(this.filteredUserInfos.map(u => u.uid), '')
            .then(userInfos => {
                this.userInfoDataSource.setUserInfos(userInfos)
            })
    }

    @Builder
    robotListModal() {
        if (this.showRobotListModal) {
            RobotListModal({
                showRobotListModal: $showRobotListModal,
                selectMode: true,
                multiSelect: false,
                onSingleSelect: (userInfo: UserInfo) => {
                    this.onClickUser?.(userInfo)
                }
            })
                .height('100%')
                .width('100%')
                .margin({ top: px2vp(AppStorage.get<number>('SafeAreaTopHeight')) })
                .backgroundColor($r('app.color.wf_background'))
        }
    }

    build() {
        Column() {
            if (this.showSearchView) {
                Row() {
                    TextInput({ placeholder: '搜索' })
                        .margin({ left: 12, right: 12 })
                        .onChange((value: string) => {
                            this.filter(value)
                        })
                        .borderRadius(Radius.sm)
                }
                .constraintSize({ minWidth: '25%', maxWidth: this.searchInputViewMaxWidth })
                .width('100%')
                .height(60)
            }
            List() {
                if (this.showRobotEntry && this.robots.length > 0) {
                    ListItem() {
                        Row() {
                            Image($r('app.media.ic_robot_colored'))
                                .draggable(false)
                                .width(scaledSize(40, this.fontScale))
                                .height(scaledSize(40, this.fontScale))
                                .borderRadius(Radius.sm)
                            Text('机器人')
                                .maxLines(1)
                                .fontSize(FontSize.sm)
                                .margin({ left: 12 })
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .fontColor($r('app.color.wf_primary_text'))
                        }
                        .width('100%')
                        .height(60)
                        .padding({ left: 12, right: 12 })
                        .stateStyles({
                            pressed: {
                                .backgroundColor($r('app.color.wf_item_pressed'))
                            },
                            normal: {
                                .backgroundColor($r('app.color.wf_background'))
                            }
                        })
                        .onClick(() => {
                            this.openRobotList()
                        })
                    }
                }

                LazyForEach(this.userInfoDataSource, (info: UIUserInfo) => {
                    ListItem() {
                        UserItemView({
                            uiUserInfo: info,
                            paddingLeft: 10,
                            paddingRight: 10,
                            onClickUser: this.onClickUser,
                        })
                    }
                    .key(info.userInfo.uid + info.userInfo.updateDt)
                }, (info: UIUserInfo) => info.userInfo.uid + '-' + info.userInfo.updateDt)
            }
            .width('100%')
            .layoutWeight(1)
            .divider({
                strokeWidth: 1,
                startMargin: scaledSize(80, this.fontScale)
            })
        }
        .width('100%')
        .height('100%')
        .bindContentCover(this.showRobotListModal,
            this.robotListModal(),
            {
                modalTransition: ModalTransition.NONE,
                onDisappear: () => {
                    // 返回关闭后复位，保证下次点击机器人还能重新打开
                    this.showRobotListModal = false
                }
            })
    }
}

class UserInfoDataSource extends BasicDataSource<UIUserInfo> {
    private userInfos: UIUserInfo[] = []

    setUserInfos(userInfos: UIUserInfo[]): void {
        this.userInfos = userInfos
        this.notifyDataReload()
    }

    public totalCount(): number {
        return this.userInfos.length
    }

    public getData(index: number): UIUserInfo {
        return this.userInfos[index]
    }
}
