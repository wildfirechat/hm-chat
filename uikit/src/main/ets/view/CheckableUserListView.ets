import CheckableUserItemView from './CheckableUserItemView'
import UserInfo from '@wfc/client/src/main/ets/wfc/model/userInfo'
import GroupInfo from '@wfc/client/src/main/ets/wfc/model/groupInfo'
import { UIUserInfo } from '../common/Types'
import BasicDataSource from '../common/BasicDataSource'
import { groupUserInfos } from '../helper/asyncTaskHelper'
import { showToast } from '../common/utils/Toast'
import Organization from '../api/model/organization'
import Robot from '../api/model/robot'
import orgServer from '../api/orgServer'
import { uikitNavigationDestinations } from '../pages/uikitNavigationConfig'
import PickOrganizationMemberModal from '../pages/organization/PickOrganizationMemberModal'
import RobotListModal from '../pages/organization/RobotListModal'
import Employee from '../api/model/employee'
import PickFavGroupModal from '../pages/picker/PickFavGroupModal'
import { FontSize, LayoutScale, Radius, scaledSize } from '../common/design/Tokens'
import { isWideScreen } from '../util/navUtil'
import { PickOrganizationMemberResult } from '../pages/organization/PickOrganizationMemberPage'
import { trustedMediaSrc } from '../util/trustedMedia'
import wfc from '@wfc/client/src/main/ets/wfc/client/wfc'
import EventType from '@wfc/client/src/main/ets/wfc/client/wfcEvent'

@Component
export default struct CheckableUserListView {
    @StorageProp('fontScale') fontScale: number = 1.0;
    @Link checkedUsers: UserInfo[]
    @State filteredUserInfos: UserInfo[] = []
    @State searchInputViewMaxWidth: string = '100%'
    @State userInfoDataSource?: UserInfoDataSource = undefined
    userInfos: UserInfo[] = []
    showCategory: boolean = false
    uncheckableUserIds: string[] = []
    initialCheckedUserIds: string[] = []
    showSearchView: boolean = false
    showOrganization: boolean = false
    showFavGroup: boolean = false
    // 选人根层级是否展示「机器人」入口；进入组织内部不展示（组织弹层/页面里没有机器人菜单）
    showRobotEntry: boolean = false
    singleCheck: boolean = false
    @State organizations?: Organization[] = []
    @State robots: Robot[] = []
    private checkedUserListScroller: Scroller = new Scroller()
    @Consume('mainNavPathStack') mainNavPathStack: NavPathStack;

    @State showPickOrganizationModal: boolean = false
    @State showRobotListModal: boolean = false
    @State robotInitialSelectedIds: string[] = []
    @State activeOrg?: Organization = undefined
    @Link @Watch('onCheckEmployee') checkedEmployees: Employee[]
    @Link @Watch('onCheckOrganization') checkedOrganizations: Organization[]
    @State showPickFavGroupModal: boolean = false
    @Link checkedFavGroupInfo: GroupInfo
    // 搜索时同时从组织结构（全部根组织）搜索到的员工，仅 showOrganization 时启用
    @State employeeSearchResults: Employee[] = []
    private searchKeyword: string = ''

    aboutToAppear() {
        this.filteredUserInfos = this.userInfos
        groupUserInfos(this.filteredUserInfos.map(u => u.uid)).then(userInfos => {
            this.userInfoDataSource = new UserInfoDataSource();
            this.userInfoDataSource.setUserInfos(userInfos)
        })

        if (this.showOrganization) {
            orgServer.getRootOrganization()
                .then(orgs => {
                    this.organizations = orgs;
                })
        }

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

    selectedRobotIds(): string[] {
        let ids: string[] = []
        this.robots.forEach((robot: Robot) => {
            // 已在群里的机器人（uncheckable）不算作本次勾选，避免「已选」数量和实际可选状态不一致
            let selected = this.checkedUsers.findIndex((userInfo: UserInfo) => userInfo.uid === robot.robotId) >= 0
                || (this.initialCheckedUserIds.indexOf(robot.robotId) >= 0
                    && this.uncheckableUserIds.indexOf(robot.robotId) < 0)
            if (selected && ids.indexOf(robot.robotId) < 0) {
                ids.push(robot.robotId)
            }
        })
        return ids
    }

    openRobotList() {
        let initialSelectedUserIds = this.selectedRobotIds()
        if (isWideScreen()) {
            this.mainNavPathStack.pushPathByName(uikitNavigationDestinations.RobotListPage, {
                'selectMode': true,
                'multiSelect': !this.singleCheck,
                'initialSelectedUserIds': initialSelectedUserIds,
                'onConfirm': (users: UserInfo[]) => {
                    this.applyRobotSelection(users)
                }
            } as Record<string, Object>)
        } else {
            this.robotInitialSelectedIds = initialSelectedUserIds
            this.showRobotListModal = true
        }
    }

    // 机器人列表返回的是机器人最终选中集合：只替换已选人员中的机器人部分，不影响联系人/组织/群聊选择
    applyRobotSelection(users: UserInfo[]) {
        if (this.singleCheck) {
            this.checkedUsers = users
        } else {
            let robotIds = this.robots.map((robot: Robot) => robot.robotId)
            this.checkedUsers = this.checkedUsers.filter((userInfo: UserInfo) => robotIds.indexOf(userInfo.uid) < 0)
            users.forEach((userInfo: UserInfo) => {
                if (this.uncheckableUserIds.indexOf(userInfo.uid) < 0
                    && this.checkedUsers.findIndex((checked: UserInfo) => checked.uid === userInfo.uid) < 0) {
                    this.checkedUsers.push(userInfo)
                }
            })
        }
        this.onCheckOrganization()
    }

    onCheckEmployee() {
        this.onCheckOrganization()
    }

    onCheckOrganization() {
        let newlyCheckedUsers = this.checkedUsers.filter(info => this.uncheckableUserIds.indexOf(info.uid) === -1)
        let checkedUserWidth = 100 / 8 * (newlyCheckedUsers.length + this.checkedOrganizations.length + this.checkedEmployees.length)
        if (checkedUserWidth > 75) {
            this.searchInputViewMaxWidth = '25%'
        } else {
            this.searchInputViewMaxWidth = (100 - checkedUserWidth) + '%'
        }
    }

    isEmployeeChecked(employee: Employee): boolean {
        return this.checkedEmployees.findIndex(e => e.employeeId === employee.employeeId) >= 0
            || this.initialCheckedUserIds.indexOf(employee.employeeId) >= 0
    }

    isEmployeeUncheckable(employee: Employee): boolean {
        return this.uncheckableUserIds.indexOf(employee.employeeId) >= 0
    }

    onCheckSearchedEmployee(employee: Employee) {
        if (this.isEmployeeUncheckable(employee)) {
            return
        }
        let index = this.checkedEmployees.findIndex(e => e.employeeId === employee.employeeId)
        if (index >= 0) {
            this.checkedEmployees.splice(index, 1)
        } else {
            this.checkedEmployees.push(employee)
            this.checkedUserListScroller.scrollEdge(Edge.End)
        }
    }

    searchEmployee(keyword: string) {
        this.searchKeyword = keyword
        // 以根组织是否加载成功作为组织服务可用的依据（能显示「组织结构」入口就能搜），
        // 不依赖 orgServer.isServiceAvailable：登录是异步的，进入选人页时可能还没完成
        if (!keyword || !this.showOrganization || !this.organizations || this.organizations.length === 0) {
            this.employeeSearchResults = []
            return
        }
        orgServer.searchEmployeeInOrganizations(this.organizations.map(o => o.id), keyword)
            .then((employees: Employee[]) => {
                // 只采用最近一次关键字的结果，避免慢请求覆盖新结果
                if (this.searchKeyword === keyword) {
                    this.employeeSearchResults = employees
                }
            })
    }

    onCheckUser = (info: UserInfo, checked?: boolean) => {
        if (this.singleCheck) {
            this.checkedUsers = checked ? [info] : []
        } else {
            let index = this.checkedUsers.findIndex(checkedUser => checkedUser.uid === info.uid)
            if (checked) {
                if (index < 0) {
                    this.checkedUsers.push(info)
                }
            } else {
                if (index >= 0) {
                    this.checkedUsers.splice(index, 1)
                }
            }
        }

        let newlyCheckedUsers = this.checkedUsers.filter(info => this.uncheckableUserIds.indexOf(info.uid) === -1)
        let checkedUserWidth = 100 / 8 * (newlyCheckedUsers.length + this.checkedOrganizations.length + this.checkedEmployees.length)
        if (checkedUserWidth > 75) {
            this.searchInputViewMaxWidth = '25%'
        } else {
            this.searchInputViewMaxWidth = (100 - checkedUserWidth) + '%'
        }

        this.checkedUserListScroller.scrollEdge(Edge.End)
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
        groupUserInfos(this.filteredUserInfos.map(u => u.uid)).then(userInfos => {
            this.userInfoDataSource?.setUserInfos(userInfos)
        })
        this.searchEmployee(key)
    }

    isChecked(userInfo: UserInfo): boolean {
        if (this.checkedUsers) {
            return this.checkedUsers.findIndex((info: UserInfo) => info.uid === userInfo.uid) >= 0
        }
        return false
    }

    isUncheckable(userInfo: UserInfo) {
        if (this.uncheckableUserIds) {
            return this.uncheckableUserIds.indexOf(userInfo.uid) >= 0
        }
        return false
    }

    @Builder
    pickOrganizationModal(org?: Organization) {
        if (org) {
            PickOrganizationMemberModal({
                showPickOrganizationModal: $showPickOrganizationModal,
                checkedEmployees: $checkedEmployees,
                checkedOrganizations: $checkedOrganizations,
                curOrganization: org
            })
                .height('100%')
                .width('100%')
                .margin({ top: px2vp(AppStorage.get<number>('SafeAreaTopHeight')) })
                .backgroundColor($r('app.color.wf_background'))
        }
    }

    // 搜索结果里的组织通讯录员工，样式与 CheckableUserItemView 保持一致；勾选的是 checkedEmployees
    @Builder
    searchedEmployeeItem(employee: Employee, showCategory: boolean) {
        Column() {
            if (showCategory) {
                Row() {
                    Text('组织通讯录')
                        .width('100%')
                        .fontSize(FontSize.sm)
                        .fontColor($r('app.color.wf_secondary_text'))
                }
                .height(32)
                .padding({ left: 12 })
                .alignItems(VerticalAlign.Center)
                .backgroundColor($r('app.color.wf_primary_background_color'))
            }
            Row() {
                Checkbox()
                    .select(this.isEmployeeChecked(employee))
                    .enabled(!this.isEmployeeUncheckable(employee))
                    .responseRegion({
                        x: 0,
                        y: 0,
                        width: 0,
                        height: 0
                    })
                Image(trustedMediaSrc(employee.portraitUrl))
                    .alt($r('app.media.avatar_def'))
                    .width(scaledSize(40, this.fontScale))
                    .height(scaledSize(40, this.fontScale))
                    .borderRadius(Radius.sm)
                    .margin({ left: 12, right: 12 })
                Column() {
                    Text(employee.name)
                        .maxLines(1)
                        .fontSize(FontSize.sm)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .fontColor($r('app.color.wf_primary_text'))
                    if (employee.title) {
                        Text(employee.title)
                            .maxLines(1)
                            .fontSize(FontSize.xs)
                            .margin({ top: 2 })
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .fontColor($r('app.color.wf_tertiary_text'))
                    }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .constraintSize({ minHeight: scaledSize(60, this.fontScale, LayoutScale.row) })
            .padding({ left: 10, right: 10 })
            .onClick(() => {
                this.onCheckSearchedEmployee(employee)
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
        .alignItems(HorizontalAlign.Start)
        .width('100%')
    }

    @Builder
    pickSingleFavGroupModal() {
        PickFavGroupModal({
            showPickFavGroupModal: $showPickFavGroupModal,
            checkedFavGroupInfo: $checkedFavGroupInfo,
        })
            .height('100%')
            .width('100%')
            .margin({ top: px2vp(AppStorage.get<number>('SafeAreaTopHeight')) })
            .backgroundColor($r('app.color.wf_background'))
    }

    @Builder
    pickRobotListModal() {
        if (this.showRobotListModal) {
            RobotListModal({
                showRobotListModal: $showRobotListModal,
                selectMode: true,
                multiSelect: !this.singleCheck,
                initialSelectedUserIds: this.robotInitialSelectedIds,
                onConfirm: (users: UserInfo[]) => {
                    this.applyRobotSelection(users)
                }
            })
                .height('100%')
                .width('100%')
                .margin({ top: px2vp(AppStorage.get<number>('SafeAreaTopHeight')) })
                .backgroundColor($r('app.color.wf_background'))
        }
    }

    // 组织结构和机器人弹层共用一个宿主节点，避免同一节点上多个 bindContentCover 相互关闭
    @Builder
    pickerContentCover() {
        if (this.showPickOrganizationModal) {
            this.pickOrganizationModal(this.activeOrg)
        } else if (this.showRobotListModal) {
            this.pickRobotListModal()
        }
    }

    build() {
        Column() {
            if (this.showSearchView) {
                List({ scroller: this.checkedUserListScroller }) {
                    ForEach(this.checkedUsers.filter(info => this.uncheckableUserIds.indexOf(info.uid) === -1), (info: UserInfo) => {
                        ListItem() {
                            Image(trustedMediaSrc(info.portrait))
                                .width(scaledSize(40, this.fontScale))
                                .height(scaledSize(40, this.fontScale))
                                .borderRadius(Radius.sm)
                                .margin({ left: 12 })
                                .onClick(() => {
                                    this.checkedUsers = this.checkedUsers.filter(userInfo => userInfo.uid !== info.uid)
                                })
                        }
                    }, (info: UserInfo) => info.uid + '-' + info.updateDt)

                    ForEach(this.checkedOrganizations, (org: Organization) => {
                        ListItem() {
                            Image(trustedMediaSrc(org.portraitUrl))
                                .alt($r('app.media.ic_deparment'))
                                .width(scaledSize(40, this.fontScale))
                                .height(scaledSize(40, this.fontScale))
                                .borderRadius(Radius.sm)
                                .margin({ left: 12 })
                                .onClick(() => {
                                    this.checkedOrganizations = this.checkedOrganizations.filter(o => o.id !== org.id)
                                })
                        }
                    }, (org: Organization) => 'org-' + org.id)

                    ForEach(this.checkedEmployees, (employee: Employee) => {
                        ListItem() {
                            Image(trustedMediaSrc(employee.portraitUrl))
                                .alt($r('app.media.avatar_def'))
                                .width(scaledSize(40, this.fontScale))
                                .height(scaledSize(40, this.fontScale))
                                .borderRadius(Radius.sm)
                                .margin({ left: 12 })
                                .onClick(() => {
                                    this.checkedEmployees = this.checkedEmployees.filter(e => e.employeeId !== employee.employeeId)
                                })
                        }
                    }, (e: Employee) => e.employeeId)

                    ListItem() {
                        Row() {
                            TextInput({ placeholder: '搜索' })
                                .margin({ left: 12, right: 12 })
                                .onChange((value: string) => {
                                    this.filter(value)
                                })
                                .borderRadius(Radius.sm)
                        }
                        .constraintSize({ minWidth: '25%', maxWidth: this.searchInputViewMaxWidth })
                    }
                }
                .scrollBar(BarState.Off)
                .listDirection(Axis.Horizontal)
                .width('100%')
                .height(60)
                .margin({ left: 12, right: 12 })
                .alignListItem(ListItemAlign.Center)
            }
            if (this.userInfoDataSource) {
                List() {
                    // 机器人与组织架构分组分开：机器人只在选人根层级显示一个入口，点进去是独立的机器人列表
                    if (this.showRobotEntry && this.robots.length > 0) {
                        ListItemGroup() {
                            ListItem() {
                                Row() {
                                    Image($r('app.media.ic_robot_colored'))
                                        .draggable(false)
                                        .width(scaledSize(40, this.fontScale))
                                        .height(scaledSize(40, this.fontScale))
                                        .borderRadius(Radius.sm)
                                    Text('机器人')
                                        .maxLines(1)
                                        .margin({ left: 12 })
                                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                                        .fontColor($r('app.color.wf_primary_text'))
                                    Blank()
                                    if (this.selectedRobotIds().length > 0) {
                                        Text(`已选 ${this.selectedRobotIds().length}/${this.robots.length}`)
                                            .fontSize(FontSize.xs)
                                            .fontColor($r('app.color.wf_tertiary_text'))
                                    }
                                }
                                .width('100%')
                                .constraintSize({ minHeight: scaledSize(60, this.fontScale, LayoutScale.row) })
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
                        .width('100%')
                        .divider({
                            strokeWidth: 1,
                            startMargin: scaledSize(64, this.fontScale)
                        })
                    }

                    ListItemGroup() {
                        if (this.organizations && this.organizations.length > 0) {
                            ForEach(this.organizations, (org: Organization, index: number) => {
                                ListItem() {
                                    Row() {
                                        Image(trustedMediaSrc(org.portraitUrl))
                                            .alt($r('app.media.ic_organization'))
                                            .width(scaledSize(40, this.fontScale))
                                            .height(scaledSize(40, this.fontScale))
                                            .borderRadius(Radius.sm)
                                        Text(org.name)
                                            .maxLines(1)
                                            .margin({ left: 12 })
                                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                                            .fontColor($r('app.color.wf_primary_text'))
                                    }
                                    .height(60)
                                    .width('100%')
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
                                        if (isWideScreen()) {
                                            this.mainNavPathStack.pushPathByName(uikitNavigationDestinations.PickOrganizationMemberPage, {
                                                'organization': org,
                                                'onChecked': (result: PickOrganizationMemberResult) => {
                                                    this.checkedEmployees = result.employees
                                                    this.checkedOrganizations = result.organizations
                                                }
                                            } as Record<string, Object>)
                                        } else {
                                            this.activeOrg = org
                                            this.showPickOrganizationModal = true
                                        }
                                    })
                                }
                                .width('100%')
                            }, (org: Organization, index: number) => org.id + '')
                        }

                        if (this.showFavGroup) {
                            ListItem() {
                                Row() {
                                    Image($r('app.media.ic_group_chat'))
                                        .width(scaledSize(40, this.fontScale))
                                        .height(scaledSize(40, this.fontScale))
                                        .borderRadius(Radius.sm)
                                    Text('群聊(保存到通讯录的群组)')
                                        .maxLines(1)
                                        .margin({ left: 12 })
                                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                                        .fontColor($r('app.color.wf_primary_text'))
                                }
                                .height(scaledSize(60, this.fontScale))
                                .width('100%')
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
                                    if (isWideScreen()) {
                                        this.mainNavPathStack.pushPathByName(uikitNavigationDestinations.PickFavGroupPage, {
                                            'onCheckFavGroup': (groupInfo: GroupInfo) => {
                                                this.checkedFavGroupInfo = groupInfo
                                            }
                                        } as Record<string, Object>)
                                    } else {
                                        this.showPickFavGroupModal = true
                                    }
                                })
                            }
                            .width('100%')
                        }
                    }
                    .width('100%')
                    .divider({ strokeWidth: 1, startMargin: 10 })

                    LazyForEach(this.userInfoDataSource, (info: UIUserInfo) => {
                        ListItem() {
                            CheckableUserItemView({
                                checkedUsers: $checkedUsers,
                                uiUserInfo: info,
                                paddingLeft: 10,
                                paddingRight: 10,
                                enable: !this.isUncheckable(info.userInfo),
                                initialChecked: this.initialCheckedUserIds.indexOf(info.userInfo.uid) >= 0,
                                onCheckUser: this.onCheckUser,
                            })
                        }
                    }, (info: UIUserInfo) => info.userInfo.uid + '-' + info.userInfo.updateDt)

                    ForEach(this.employeeSearchResults, (employee: Employee, index: number) => {
                        ListItem() {
                            this.searchedEmployeeItem(employee, index === 0)
                        }
                    }, (employee: Employee) => 'search-employee-' + employee.employeeId)
                }
                .width('100%')
                .layoutWeight(1)
                .backgroundColor($r('app.color.wf_background'))
                .divider({
                    strokeWidth: 1,
                    startMargin: scaledSize(80, this.fontScale),
                })
                // 不能和组织结构的 bindContentCover 绑在同一个组件上：全模态按宿主节点区分，同一节点上后一个
                // bindContentCover(isShow=false) 会把前一个刚打开的模态关掉，导致点「组织结构」大概率没反应。
                // 入口就在这个 List 里，绑在这里即可。
                .bindContentCover(!isWideScreen() && this.showPickFavGroupModal,
                    this.pickSingleFavGroupModal(),
                    {
                        modalTransition: ModalTransition.NONE,
                        onDisappear: () => {
                        }
                    })
            } else {
                Text('加载中..')
                    .fontColor($r('app.color.wf_tertiary_text'))
            }
        }
        .width('100%')
        .height('100%')
        .bindContentCover(!isWideScreen() && (this.showPickOrganizationModal || this.showRobotListModal),
            this.pickerContentCover(),
            {
                modalTransition: ModalTransition.NONE,
                onDisappear: () => {
                    // 用户点系统返回/导航返回关闭弹层时，必须同步关闭状态，
                    // 否则 showRobotListModal 仍为 true，再次点机器人不会重新弹出
                    this.showPickOrganizationModal = false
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
