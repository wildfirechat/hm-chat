import wfc from '@wfc/client/src/main/ets/wfc/client/wfc'
import EventType from '@wfc/client/src/main/ets/wfc/client/wfcEvent'
import ConnectionStatus from '@wfc/client/src/main/ets/wfc/client/connectionStatus'
import { UIUserInfo } from '../common/Types'
import BasicDataSource from '../common/BasicDataSource'
import { loadAndGroupContactUserInfos } from '../helper/asyncTaskHelper'
import { uikitNavigationDestinations } from './uikitNavigationConfig'
import orgServer from '../api/orgServer'
import Config from '@wfc/client/src/main/ets/config'
import UserInfo from '@wfc/client/src/main/ets/wfc/model/userInfo'
import { showToast } from '../common/utils/Toast'
import UserSettingScope from '@wfc/client/src/main/ets/wfc/client/userSettingScope'
import { FontSize, Radius, scaledSize, LayoutScale } from '../common/design/Tokens'
import { pushOrReplaceDetail } from '../util/navUtil'
import { trustedMediaSrc } from '../util/trustedMedia'

interface ContactListHeader {
    title: string,
    icon: ResourceStr
    // badgeValue 优先级更高
    badgeCount: number,
    badgeValue: string,
    action: () => void
    // 组织架构机器人入口，用于数据刷新时定位并去重
    isRobot?: boolean
}

@Component
export default struct ContactListTab {
    @StorageProp('fontScale') fontScale: number = 1.0;
    @Link contactTabUnreadCount: number
    @Consume('mainNavPathStack') mainNavPathStack: NavPathStack;
    @State contactListHeaders: ContactListHeader[] = [
        {
            title: '新的朋友',
            icon: $r('app.media.ic_new_friend'),
            badgeCount: 0,
            badgeValue: '',
            action: () => {
                wfc.clearUnreadFriendRequestStatus()
                this.contactTabUnreadCount = 0
                let header = this.contactListHeaders[0]
                header.badgeCount = 0
                // 强制触发刷新
                this.contactListHeaders.splice(0, 1, header)
                pushOrReplaceDetail(this.mainNavPathStack, uikitNavigationDestinations.FriendRequestListPage)
            }
        },
        {
            title: '群组(保存到通讯录的群组)',
            icon: $r('app.media.ic_group_chat'),
            badgeCount: 0,
            badgeValue: '',
            action: () => {
                pushOrReplaceDetail(this.mainNavPathStack, uikitNavigationDestinations.FavGroupListPage)
            }
        },
        {
            title: '频道',
            icon: $r('app.media.ic_channel_1'),
            badgeCount: 0,
            badgeValue: '',
            action: () => {
                pushOrReplaceDetail(this.mainNavPathStack, uikitNavigationDestinations.ChannelListPage)
            }
        },
    ]
    private contactDataSource: ContactDataSource = new ContactDataSource()
    private contactCategories = [
        '↑', '☆', 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H',
        'I', 'J', 'K', 'L', 'M', 'N', 'O', 'P', 'Q', 'R',
        'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z', '#'
    ]
    private scroller: Scroller = new Scroller()
    private lastFavUserCount = 0
    // 组织架构入口加载完成之前，机器人数据先到了也不插入，保证「机器人」排在组织架构之后
    private organizationLoaded = false

    aboutToAppear() {
        this.contactListHeaders[0].badgeCount = this.contactTabUnreadCount

        this.loadContact()
        this.loadMyOrganization()
        wfc.eventEmitter!.on(EventType.ConnectionStatusChanged, this.onConnectionStatusChange)
        wfc.eventEmitter!.on(EventType.UserOnlineEvent, this.onUserOnlineState)
        wfc.eventEmitter?.on(EventType.UserInfosUpdate, this.onUserInfosUpdate)
        wfc.eventEmitter?.on(EventType.SettingUpdate, this.onSettingUpdate)
        wfc.eventEmitter?.on(EventType.FriendListUpdate, this.onFriendListUpdate)
        wfc.eventEmitter?.on(EventType.FriendRequestUpdate, this.onFriendRequestUpdate)
        wfc.eventEmitter?.on(EventType.OrgRobotsUpdate, this.onOrgRobotsUpdate)

        this.lastFavUserCount = wfc.getUserSettings(UserSettingScope.FavoriteUser).filter(record => record.value === '1').length
    }

    aboutToDisappear() {
        wfc.eventEmitter!.off(EventType.ConnectionStatusChanged, this.onConnectionStatusChange)
        wfc.eventEmitter!.off(EventType.UserOnlineEvent, this.onUserOnlineState)
        wfc.eventEmitter?.off(EventType.UserInfosUpdate, this.onUserInfosUpdate)
        wfc.eventEmitter?.off(EventType.SettingUpdate, this.onSettingUpdate)
        wfc.eventEmitter?.off(EventType.FriendListUpdate, this.onFriendListUpdate)
        wfc.eventEmitter?.off(EventType.FriendRequestUpdate, this.onFriendRequestUpdate)
        wfc.eventEmitter?.off(EventType.OrgRobotsUpdate, this.onOrgRobotsUpdate)
    }

    onConnectionStatusChange = (status: number) => {
        if (status === ConnectionStatus.ConnectionStatusConnected) {
            this.loadContact()
        }
    }
    onUserInfosUpdate = (infos: UserInfo[]) => {
        if (wfc.getConnectionStatus() === ConnectionStatus.ConnectionStatusConnected) {
            this.loadContact()
        }
    }
    onSettingUpdate = () => {
        let favUserCount = wfc.getUserSettings(UserSettingScope.FavoriteUser).filter(record => record.value === '1').length
        if (this.lastFavUserCount !== favUserCount) {
            this.lastFavUserCount = favUserCount
            if (wfc.getConnectionStatus() === ConnectionStatus.ConnectionStatusConnected) {
                this.loadContact()
            }
        }
    }
    onFriendListUpdate = () => {
        this.loadContact()
    }
    onFriendRequestUpdate = () => {
        this.loadUnreadFriendRequestCount()
    }
    onOrgRobotsUpdate = () => {
        this.refreshRobotHeader()
    }

    onUserOnlineState = (status: number) => {
        let userOnlineStateMap = wfc.getUserOnlineStateMap();

        let groupedContactUserInfos = this.contactDataSource.groupedContactUserInfos.map(uiUserinfo => {
            uiUserinfo.onlineState = userOnlineStateMap.get(uiUserinfo.userInfo.uid)
            return uiUserinfo
        })
        this.contactDataSource.setContactInfos(groupedContactUserInfos)
    }

    loadContact() {
        loadAndGroupContactUserInfos(true).then(groupedUserInfos => {
            let userOnlineStateMap = wfc.getUserOnlineStateMap();
            let groupedContactUserInfos = groupedUserInfos.map(uiUserinfo => {
                uiUserinfo.onlineState = userOnlineStateMap.get(uiUserinfo.userInfo.uid)
                return uiUserinfo
            })
            this.contactDataSource.setContactInfos(groupedContactUserInfos)
        })
    }

    loadUnreadFriendRequestCount() {
        let unreadFriendRequestCount = wfc.getUnreadFriendRequestCount()
        let header = this.contactListHeaders[0]
        header.badgeCount = unreadFriendRequestCount
        // 强制触发刷新
        this.contactListHeaders.splice(0, 1, header)
    }

    async loadMyOrganization() {
        if (!Config.ORGANIZATION_SERVER && !Config.ORGANIZATION_SERVER_BACKUP) {
            return
        }
        let rootOrgs = await orgServer.getRootOrganization()
        rootOrgs.forEach(org => {
            this.contactListHeaders.push({
                title: org.name,
                icon: $r('app.media.ic_organization'),
                badgeCount: 0,
                badgeValue: '',
                action: () => {
                    pushOrReplaceDetail(this.mainNavPathStack, uikitNavigationDestinations.OrganizationTreePage, { 'organization': org } as Record<string, Object>)
                }
            })
        })

        let myOrgRelations = await orgServer.getRelationShip(wfc.getUserId())
        // 与 iOS WFCUOrganizationCache.bottomOrganizationIds 对齐：
        // 只展示当前用户直属（bottom=true）的部门，而不是把用户所在的整条组织路径都展示出来
        let orgIds = myOrgRelations.filter(rs => rs.bottom).map(rs => rs.organizationId)
        let myOrgs = await orgServer.getOrganizations(orgIds)
        myOrgs.forEach(org => {
            this.contactListHeaders.push({
                title: org.name,
                icon: $r('app.media.ic_organization_expended'),
                badgeCount: 0,
                badgeValue: '',
                action: () => {
                    pushOrReplaceDetail(this.mainNavPathStack, uikitNavigationDestinations.OrganizationTreePage, { 'organization': org } as Record<string, Object>)
                }
            })

        })

        this.organizationLoaded = true
        // 先展示上次缓存的机器人入口，网络返回后再刷新；不阻塞组织架构入口的展示
        this.refreshRobotHeader()
        orgServer.loadCompanyRobots()
            .then(() => {
                this.refreshRobotHeader()
            })
            .catch((err: Error) => {
                console.error('load organization robots failed', err)
            })
    }

    // 组织架构入口之下增加独立的「机器人」item，有机器人才显示
    refreshRobotHeader() {
        let robots = orgServer.getCachedRobots()
        let index = this.contactListHeaders.findIndex((header: ContactListHeader) => header.isRobot === true)
        if (robots.length === 0) {
            if (index >= 0) {
                this.contactListHeaders.splice(index, 1)
            }
            return
        }
        if (!this.organizationLoaded || index >= 0) {
            // 组织架构还没加载完时等它加载完再插入，避免机器人排到组织架构前面
            return
        }
        this.contactListHeaders.push({
            title: '机器人',
            icon: $r('app.media.ic_robot_colored'),
            badgeCount: 0,
            badgeValue: '',
            isRobot: true,
            action: () => {
                pushOrReplaceDetail(this.mainNavPathStack, uikitNavigationDestinations.RobotListPage, {} as Record<string, Object>)
            }
        })
    }

    onPageShow() {
    }

    scrollContactListToCategory(category: string) {
        let listIndex = 0
        if (category === '↑') {
            listIndex = 0
        } else if (category === '☆') {
            listIndex = this.contactListHeaders.length
        } else {
            listIndex = -1
            for (let i = 0; i < this.contactDataSource.groupedContactUserInfos.length; i++) {
                let gu = this.contactDataSource.groupedContactUserInfos[i]
                if (gu.category === category) {
                    listIndex = this.contactListHeaders.length + i
                    break
                }
            }
        }
        if (listIndex !== -1) {
            this.scroller.scrollToIndex(listIndex)
        }
    }

    build() {
        Stack() {
            Column() {
                Text('联系人列表加载中...')
            }
            .justifyContent(FlexAlign.Center)
            .align(Alignment.Center)
            .width('100%')
            .height('100%')

            Column() {
                List({ scroller: this.scroller }) {
                    // TODO lazyForEach https://developer.huawei.com/consumer/cn/doc/harmonyos-guides-V2/ui-ts-performance-improvement-recommendation-0000001477981001-V2
                    // header
                    ForEach(this.contactListHeaders,
                        (header: ContactListHeader) => {
                            ListItem() {
                                Row() {
                                    Image(header.icon)
                                        .width(scaledSize(40, this.fontScale))
                                        .height(scaledSize(40, this.fontScale))
                                        .draggable(false)
                                        .borderRadius(Radius.sm)
                                    if (header.badgeValue) {
                                        Badge({
                                            position: BadgePosition.Right,
                                            value: header.badgeValue,
                                            style: { badgeSize: scaledSize(14, this.fontScale), badgeColor: $r('app.color.wf_badge_color') }
                                        }) {
                                            Text(header.title)
                                                .fontColor($r('app.color.wf_primary_text'))
                                                .padding({ left: 16 })
                                                .width('100%')
                                                .maxLines(1)
                                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                        }
                                        .padding({ left: 20 })
                                        .layoutWeight(1)
                                    } else {
                                        Badge({
                                            position: BadgePosition.Right,
                                            maxCount: 99,
                                            count: header.badgeCount,
                                            style: { badgeSize: scaledSize(14, this.fontScale), badgeColor: $r('app.color.wf_badge_color') }
                                        }) {
                                            Text(header.title)
                                                .fontColor($r('app.color.wf_primary_text'))
                                                .padding({ left: 16 })
                                                .width('100%')
                                                .maxLines(1)
                                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                        }
                                        .padding({ left: 20 })
                                        .layoutWeight(1)
                                    }
                                }
                                .onClick(() => {
                                    header.action()
                                })
                                .padding({ left: 16, right: 12 })
                                .width('100%')
                                .constraintSize({ minHeight: scaledSize(60, this.fontScale, LayoutScale.row) })
                            }
                            .stateStyles({
                                pressed: {
                                    .backgroundColor($r('app.color.wf_item_pressed'))
                                },
                                normal: {
                                    .backgroundColor(Color.Transparent)
                                }
                            })
                        },
                        (header: ContactListHeader) => header.title + '-' + header.badgeCount + '-' + header.badgeValue
                    )

                    // fav contact && contact
                    LazyForEach(this.contactDataSource, (groupedUserInfo: UIUserInfo) => {
                        ListItem() {
                            Column() {
                                if (groupedUserInfo.showCategory) {
                                    Row() {
                                        Text(groupedUserInfo.category)
                                            .width('100%')
                                            .fontSize(FontSize.sm)
                                            .fontColor($r('app.color.wf_secondary_text'))
                                    }
                                    .height(32)
                                    .padding({ left: 16 })
                                    .alignItems(VerticalAlign.Center)
                                    .backgroundColor($r('app.color.wf_secondary_background'))
                                }
                                Row() {
                                    Image(trustedMediaSrc(groupedUserInfo.userInfo.portrait))
                                        .alt($r('app.media.avatar_def'))
                                        .draggable(false)
                                        .width(scaledSize(40, this.fontScale))
                                        .height(scaledSize(40, this.fontScale))
                                        .borderRadius(Radius.sm)
                                    Column() {
                                        Text(groupedUserInfo.userInfo.friendAlias ? groupedUserInfo.userInfo.friendAlias : groupedUserInfo.userInfo.displayName)
                                            .fontColor($r('app.color.wf_primary_text'))
                                            .maxLines(1)
                                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                                            .width('100%')
                                            .padding({ left: 16 })
                                        if (groupedUserInfo.onlineState) {
                                            Text(groupedUserInfo.onlineState.desc())
                                                .fontColor($r('app.color.wf_tertiary_text'))
                                                .maxLines(1)
                                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                                .width('100%')
                                                .padding({ left: 16, top: 4 })
                                                .fontSize(FontSize.xs)
                                        }
                                    }
                                    .layoutWeight(1)
                                    .alignItems(HorizontalAlign.Start)
                                }
                                .constraintSize({ minHeight: scaledSize(60, this.fontScale, LayoutScale.row) })
                                .width('100%')
                                .padding({ left: 16, right: 12,top:8, bottom:8 })
                                .onClick(() => {
                                    pushOrReplaceDetail(this.mainNavPathStack, uikitNavigationDestinations.UserInfoPage, {
                                        'userInfo': groupedUserInfo.userInfo
                                    } as Record<string, Object>)
                                })
                            }
                            .alignItems(HorizontalAlign.Start)
                            .width('100%')
                        }
                        .stateStyles({
                            pressed: {
                                .backgroundColor($r('app.color.wf_item_pressed'))
                            },
                            normal: {
                                .backgroundColor(Color.Transparent)
                            }
                        })
                    }, (info: UIUserInfo) => info.category + '-' + info.userInfo.uid + '-' + info.userInfo.updateDt + '-' + info.userInfo.friendAlias)
                }
                .divider({
                    strokeWidth: 0.4,
                    color: $r('app.color.wf_divider'),
                    // TODO groupedUserInfo 里面添加一个 isLast，然后就能实现动态 startMargin 了
                    startMargin: scaledSize(72, this.fontScale),
                })
                .scrollBar(BarState.Off)
                .width('100%')
                .height('100%')
                .contentEndOffset(56)
            }
            .height('100%')
            .width('100%')
            .justifyContent(FlexAlign.Start)
            .backgroundColor($r('app.color.wf_background'))
            .padding({ top: 4 })

            AlphabetIndexer({ arrayValue: this.contactCategories, selected: 0 })
                .selectedColor(Color.White)// 选中项文本颜色
                .popupColor($r('app.color.wf_primary_text'))// 弹出框文本颜色
                .selectedBackgroundColor($r('app.color.wf_alphabet_indexer_selected_bg'))// 选中项背景颜色
                .popupBackground($r('app.color.wf_alphabet_indexer_popup_bg'))// 弹出框背景颜色
                .usingPopup(true)// 是否显示弹出框
                .selectedFont({ size: 16, weight: FontWeight.Bolder })// 选中项字体样式
                .popupFont({ size: 32, weight: FontWeight.Bolder })// 弹出框内容的字体样式
                .itemSize(28)// 每一项的尺寸大小
                .alignStyle(IndexerAlign.Left)// 弹出框在索引条右侧弹出
                .onSelect((index: number) => {
                    let alphabet = this.contactCategories[index];
                    this.scrollContactListToCategory(alphabet)
                })
                .popupPosition({ x: -100, y: 100 })
                .onRequestPopupData((index: number) => {
                    // if (this.alphabetIndex[index] == 'A') {
                    //     return this.arrayA // 当选中A时，弹出框里面的提示文本列表显示A对应的列表arrayA，选中B、C、L时也同样
                    // } else if (this.value[index] == 'B') {
                    //     return this.arrayB
                    // } else if (this.value[index] == 'C') {
                    //     return this.arrayC
                    // } else if (this.value[index] == 'L') {
                    //     return this.arrayL
                    // } else {
                    //     return [] // 选中其余子母项时，提示文本列表为空
                    // }
                    let alphabet = this.contactCategories[index];
                    this.scrollContactListToCategory(alphabet)
                    return []
                })
                .onPopupSelect((index: number) => {
                    console.info('onPopupSelected:' + index)
                })
        }
        .alignContent(Alignment.End)
        .width('100%')
        .height('100%')
    }
}

class ContactDataSource extends BasicDataSource<UIUserInfo> {
    groupedContactUserInfos: UIUserInfo[] = []

    setContactInfos(userInfos: UIUserInfo[]): void {
        this.groupedContactUserInfos = userInfos
        this.notifyDataReload()
    }

    setFavContactInfos(userInfos: UIUserInfo[]): void {
        this.notifyDataReload()
    }

    public totalCount(): number {
        return this.groupedContactUserInfos.length
    }

    public getData(index: number): UIUserInfo {
        return this.groupedContactUserInfos[index]
    }
}
