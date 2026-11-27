// 引入包名
import http from '@ohos.net.http';
import selfSignedCertUtils from '@wfc/client/src/main/ets/wfc/util/selfSignedCertUtils';
import data_preferences from '@ohos.data.preferences';
import wfc from '@wfc/client'
import Config from '@wfc/client/src/main/ets/config';
import common from '@ohos.app.ability.common';
import url from '@ohos.url';
import OrgServerError from './orgServerError';
import Organization from './model/organization';
import OrganizationRelationShip from './model/organizationRelationShip';
import OrganizationEx from './model/organizationEx';
import Employee from './model/employee';
import EmployeeEx from './model/employeeEx';
import Robot from './model/robot';
import UserInfo from '@wfc/client/src/main/ets/wfc/model/userInfo';
import EventType from '@wfc/client/src/main/ets/wfc/client/wfcEvent';
import { parseHostAndPort } from './Util';

class OrgServer {
    authToken = '';
    isServiceAvailable = false;
    private isInitialized = false
    private currentHostPort = '';
    // 组织架构机器人的内存缓存，配合 preferences 持久化，供联系人/选人界面直接读取
    private robots: Robot[] = []
    private robotsRestored = false
    // 本次启动只请求一次，登录成功和获取根组织成功都会触发，用同一个 Promise 去重
    private robotsLoadPromise?: Promise<Robot[]>;

    private baseUrl(): string {
        let address = Config.getOrganizationServer();
        if (!address) {
            console.error('Organization server address not configured');
            return '';
        }
        return address;
    }

    // 神奇，会比 entryAbility 的 onCreate 还早早还行
    constructor() {
    }

    login(): Promise<void> {
        return new Promise((resolve, reject) => {
            wfc.getAuthCode('admin', 2, '', (code: string) => {
                let path = '/api/user_login';
                this._post(path, {
                    'authCode': code
                } as Record<string, Object>)
                    .then((result: object) => {
                        // 与 Android 端一致：登录组织服务成功后才视为可用，搜索等功能依赖这个标记
                        this.isServiceAvailable = true
                        resolve()
                        // 登录成功后加载组织架构机器人；本次启动只请求一次，失败时保留本地缓存
                        this.loadCompanyRobots().catch((err: Error) => {
                            console.error('loadCompanyRobots after login failed', err)
                        })
                    })
                    .catch((err: OrgServerError) => {
                        this.isServiceAvailable = false
                        reject(err)
                    })
            }, (err: number) => {
                this.isServiceAvailable = false
                reject(new Error('getAuthCode error' + err))
            })
        })
    }

    async getRootOrganization(): Promise<Organization[]> {
        let result = await this._post('/api/organization/root');
        let organizations = result as Organization[]
        // 根组织获取成功后，按公司根组织请求机器人（内部保证本次启动只请求一次）
        this.loadCompanyRobots(organizations).catch((err: Error) => {
            console.error('loadCompanyRobots after root organization failed', err)
        })
        return organizations
    }

    /**
     * 获取公司根组织下的机器人。响应按 sort 升序由服务端保证，这里仍按 sort 再排一次，
     * 多个公司根组织下重复的机器人按 robotId 去重。
     */
    async getCompanyRobots(companyId: number): Promise<Robot[]> {
        let result = await this._post('/api/company/robots', { 'companyId': companyId } as Record<string, Object>);
        let records = result as Record<string, Object>[]
        let robots: Robot[] = []
        if (!Array.isArray(records)) {
            return robots
        }
        records.forEach((record: Record<string, Object>) => {
            let robot = Robot.fromRecord(record)
            if (robot.robotId) {
                robots.push(robot)
            }
        })
        return robots
    }

    /**
     * 同步读取机器人缓存。首次调用时从 preferences 恢复上次登录缓存的机器人，
     * 使联系人/选人界面在网络返回前也能正常显示机器人入口。
     */
    getCachedRobots(): Robot[] {
        this.restoreRobots()
        return this.robots
    }

    /**
     * 加载组织架构机器人：先恢复本地缓存，再按公司根组织并发请求并合并去重。
     * 同一进程内只真正请求一次（登录成功、获取根组织成功等多个入口共享同一个 Promise）。
     * 所有公司请求都失败时保留本地缓存，避免网络抖动把机器人入口清空。
     */
    loadCompanyRobots(companies?: Organization[]): Promise<Robot[]> {
        if (this.robotsLoadPromise) {
            return this.robotsLoadPromise
        }
        this.robotsLoadPromise = this.doLoadCompanyRobots(companies)
        return this.robotsLoadPromise
    }

    private async doLoadCompanyRobots(companies?: Organization[]): Promise<Robot[]> {
        this.restoreRobots()
        if (!Config.getOrganizationServer()) {
            return this.robots
        }

        let rootOrganizations: Organization[] = companies ?? []
        if (rootOrganizations.length === 0) {
            try {
                rootOrganizations = await this.fetchRootOrganizations()
            } catch (err) {
                console.error('loadCompanyRobots get root organization failed', err)
                return this.robots
            }
        }

        let validCompanies = rootOrganizations.filter((org: Organization) => org.id > 0)
        if (validCompanies.length === 0) {
            return this.robots
        }

        let resultList = await Promise.all(validCompanies.map((org: Organization): Promise<Robot[] | null> => {
            return this.getCompanyRobots(org.id)
                .then((robots: Robot[]): Robot[] => robots ?? [])
                .catch((err: Error): null => {
                    console.error('getCompanyRobots error', org.id, err)
                    return null
                })
        }))

        let successCount = 0
        let robotMap = new Map<string, Robot>()
        resultList.forEach((robots: Robot[] | null) => {
            if (robots === null) {
                return
            }
            successCount++
            robots.forEach((robot: Robot) => {
                if (robot.robotId && !robotMap.has(robot.robotId)) {
                    robotMap.set(robot.robotId, robot)
                }
            })
        })

        if (successCount === 0) {
            // 全部请求失败：保留缓存，本次启动不再重试
            return this.robots
        }

        let merged = Array.from(robotMap.values())
        merged.sort((a: Robot, b: Robot) => {
            if (a.sort !== b.sort) {
                return a.sort - b.sort
            }
            return a.robotId < b.robotId ? -1 : (a.robotId > b.robotId ? 1 : 0)
        })

        this.robots = merged
        this.robotsRestored = true
        this.persistRobots()
        // 通知联系人/选人界面刷新机器人入口与列表
        wfc.eventEmitter?.emit(EventType.OrgRobotsUpdate)
        return this.robots
    }

    /** 退出登录时清理内存缓存，避免同一进程内切换账号后看到上一个账号的机器人 */
    resetOrganizationRobots(): void {
        this.robots = []
        this.robotsRestored = false
        this.robotsLoadPromise = undefined
    }

    private async fetchRootOrganizations(): Promise<Organization[]> {
        let result = await this._post('/api/organization/root');
        return result as Organization[]
    }

    private restoreRobots(): void {
        if (this.robotsRestored) {
            return
        }
        this.robotsRestored = true
        if (!Config.getOrganizationServer()) {
            return
        }
        try {
            this._ensureInitialized()
            let context = AppStorage.get<common.UIAbilityContext>('context');
            if (!context) {
                return
            }
            let preference = data_preferences.getPreferencesSync(context.getApplicationContext(), {
                name: 'wfcstore'
            })
            let raw = preference.getSync(this.robotsStorageKey(), '') as string
            if (!raw) {
                return
            }
            let records = JSON.parse(raw) as Record<string, Object>[]
            if (!Array.isArray(records)) {
                return
            }
            let robots: Robot[] = []
            records.forEach((record: Record<string, Object>) => {
                let robot = Robot.fromRecord(record)
                if (robot.robotId) {
                    robots.push(robot)
                }
            })
            robots.sort((a: Robot, b: Robot) => a.sort - b.sort)
            this.robots = robots
        } catch (err) {
            console.error('restore organization robots failed', err)
        }
    }

    private persistRobots(): void {
        try {
            let context = AppStorage.get<common.UIAbilityContext>('context');
            if (!context) {
                return
            }
            let preference = data_preferences.getPreferencesSync(context.getApplicationContext(), {
                name: 'wfcstore'
            })
            preference.putSync(this.robotsStorageKey(),
                JSON.stringify(this.robots.map((robot: Robot) => robot.toRecord())))
            preference.flush().catch((err: Error) => {
                console.error('persist organization robots failed', err)
            })
        } catch (err) {
            console.error('persist organization robots failed', err)
        }
    }

    private robotsStorageKey(): string {
        return `organizationRobots:${this.storageKeySuffix()}`
    }

    async getRelationShip(employeeId: string): Promise<OrganizationRelationShip[]> {
        let result = await this._post('/api/relationship/employee', { 'employeeId': employeeId } as Record<string, string>);
        return result as OrganizationRelationShip[]
    }

    async getOrganizationEx(orgId: number): Promise<OrganizationEx> {
        let result = await this._post('/api/organization/query_ex', { 'id': orgId } as Record<string, Object>);
        let orgEx = result as OrganizationEx;
        this.fillDefaultPortraitList(orgEx.employees);
        return orgEx;
    }

    async getOrganizations(orgIds: number[]): Promise<Organization[]> {
        let result = await this._post('/api/organization/query_list', { 'ids': orgIds } as Record<string, Object>);
        return result as Organization[]
    }

    async getOrganizationEmployees(orgIds: number[]): Promise<Employee[]> {
        let employeeIds = await this._post('/api/organization/batch_employees', { 'ids': orgIds } as Record<string, Object>);
        let employees = await this.getEmployeeList(employeeIds as string[]);
        this.fillDefaultPortraitList(employees)
        return employees
    }

    async getOrgEmployees(orgId: number) {
        let employeeIds = await this._post('/api/organization/employees', { 'ids': [orgId] } as Record<string, Object>);
        let employees = await this.getEmployeeList(employeeIds as string[]);
        this.fillDefaultPortraitList(employees)
        return employees
    }

    async getEmployeeList(employeeIds: string[]): Promise<Employee[]> {
        let result = await this._post('/api/employee/query_list', { 'employeeIds': employeeIds } as Record<string, Object>)
        this.fillDefaultPortraitList(result as Employee[])
        return result as Employee[]
    }

    async getEmployee(employeeId: string): Promise<Employee> {
        let result = await this._post('/api/employee/query', { 'employeeId': employeeId } as Record<string, Object>);
        this.fillDefaultPortrait(result as Employee)
        return result as Employee;
    }

    async getEmployeeEx(employeeId: string): Promise<EmployeeEx> {
        let result = await this._post('/api/employee/query_ex', { 'employeeId': employeeId } as Record<string, Object>);
        let empEx = result as EmployeeEx;
        this.fillDefaultPortrait(empEx.employee ?? null);
        return empEx;
    }

    // orgId 为 0 时搜索全部员工；count 不传时服务端默认 20 条
    async searchEmployee(orgId: number, keyword: string, count?: number): Promise<Employee[]> {
        let params: Record<string, Object> = { 'organizationId': orgId, 'keyword': keyword }
        if (count) {
            params['count'] = count
            params['page'] = 0
        }
        let result = await this._post('/api/employee/search', params);
        let pageResponse = result as Record<string, Object>;
        let contents = pageResponse['contents'] as Employee[];
        this.fillDefaultPortraitList(contents);
        return contents;
    }

    // 在多个组织（通常是全部根组织）下并行搜索员工，按 employeeId 去重合并；单个组织搜索失败不影响其他组织的结果
    async searchEmployeeInOrganizations(orgIds: number[], keyword: string): Promise<Employee[]> {
        let resultList = await Promise.all(orgIds.map((orgId: number): Promise<Employee[]> => {
            return this.searchEmployee(orgId, keyword, 50)
                .then((employees: Employee[]): Employee[] => employees ?? [])
                .catch((err: Error): Employee[] => {
                    console.error('searchEmployee error', orgId, err)
                    return []
                })
        }))
        let employeeMap = new Map<string, Employee>()
        resultList.forEach((employees: Employee[]) => {
            employees.forEach((e: Employee) => {
                if (!employeeMap.has(e.employeeId)) {
                    employeeMap.set(e.employeeId, e)
                }
            })
        })
        return Array.from(employeeMap.values())
    }

    async getOrganizationPath(orgId: number): Promise<Organization[]> {
        return (await this._getOrganizationPath(orgId)).reverse()
    }

    async _getOrganizationPath(orgId: number): Promise<Organization[]> {
        let pathList: Organization[] = [];
        let org = await this._getOrganizationSync(orgId);
        if (org) {
            pathList.push(org)
            if (org.parentId) {
                pathList.push(...await this._getOrganizationPath(org.parentId));
            }
            return pathList
        } else {
            return []
        }
    }

    async _getOrganizationSync(orgId: number): Promise<Organization | null> {
        let orgs = await this.getOrganizations([orgId])
        return orgs && orgs.length > 0 ? orgs[0] : null;
    }

    employeeToUserInfo(employee: Employee): UserInfo {
        let userInfo = new UserInfo();
        userInfo.uid = employee.employeeId;
        userInfo.name = employee.name;
        userInfo.displayName = employee.name;
        userInfo.portrait = employee.portraitUrl ? employee.portraitUrl : Config.DEFAULT_PORTRAIT_URL;
        userInfo.gender = employee.gender;
        userInfo.mobile = employee.mobile;
        userInfo.email = employee.email;
        userInfo.updateDt = employee.updateDt;
        //0 normal; 1 robot; 2 thing;
        userInfo.type = 1;
        userInfo.deleted = 0;
        return userInfo;
    }

    private fillDefaultPortrait(obj: Employee | null): void {
        if (!obj) return;
        if (!obj.portraitUrl || !obj.portraitUrl.startsWith('http')) {
            let appServer = Config.getAppServer();
            if (appServer) {
                obj.portraitUrl = `${appServer}/avatar?name=${encodeURIComponent(obj.name)}`;
            }
        }
    }

    private fillDefaultPortraitList(list: Employee[] | null): void {
        if (!list) return;
        list.forEach(item => this.fillDefaultPortrait(item));
    }


    /**
     * 单域名按路径承载多个服务时（如 https://域名/app 与 https://域名/org），
     * 仅用 host-port 作为 key 会导致不同服务的 authToken 互相覆盖，
     * 表现为 IM 登录正常但操作时提示"没有登录"。
     * 这里把 URL 路径首段（app / org / open ...）纳入 key 加以区分。
     */
    private authTokenStorageKey(): string {
        return `authToken:${this.storageKeySuffix()}`
    }

    // 按 host-port + URL 路径首段区分不同服务的存储 key
    private storageKeySuffix(): string {
        let prefix = '';
        try {
            let parsed = url.URL.parseURL(this.baseUrl());
            let segments = parsed.pathname ? parsed.pathname.split('/').filter((s: string) => s.length > 0) : [];
            if (segments.length > 0) {
                prefix = segments[0];
            }
        } catch (e) {
        }
        return prefix.length > 0 ? `${this.currentHostPort}-${prefix}` : this.currentHostPort;
    }

    _init() {
        let context = AppStorage.get<common.UIAbilityContext>('context');
        let preference = data_preferences.getPreferencesSync(context?.getApplicationContext(), {
            name: 'wfcstore'
        })

        // 兼容 Android 端迁移过来的数据
        let hostPort = parseHostAndPort(this.baseUrl())
        this.currentHostPort = `${hostPort.host}-${hostPort.port}`;
        this.authToken = preference.getSync(this.authTokenStorageKey(), '') as string
        // 兼容旧版本仅按 host-port 保存的 token
        if (!this.authToken) {
            this.authToken = preference.getSync(`authToken:${this.currentHostPort}`, '') as string
        }
    }

    private _ensureInitialized() {
        let hostPort = parseHostAndPort(this.baseUrl())
        let newHostPort = `${hostPort.host}-${hostPort.port}`;
        if (!this.isInitialized || this.currentHostPort !== newHostPort) {
            this._init()
            this.isInitialized = true
        }
    }

    _post(path: string, data?: string | object): Promise<object> {
        this._ensureInitialized()
        return new Promise((resolve, reject) => {
            let httpRequest = http.createHttp();
            console.log('request', path, data)
            httpRequest.request(// 填写HTTP请求的URL地址，可以带参数也可以不带参数。URL地址需要开发者自定义。请求的参数可以在extraData中指定
                this.baseUrl() + path,
                {
                    method: http.RequestMethod.POST, // 可选，默认为http.RequestMethod.GET
                    // 开发者根据自身业务需要添加header字段
                    header: {
                        'Content-Type': 'application/json',
                        'authToken': this.authToken
                    },
                    // 当使用POST请求时此字段用于传递内容
                    extraData: data,
                    expectDataType: http.HttpDataType.OBJECT, // 可选，指定返回数据的类型
                    usingCache: true, // 可选，默认为true
                    priority: 1, // 可选，默认为1
                    connectTimeout: 60000, // 可选，默认为60000ms
                    readTimeout: 60000, // 可选，默认为60000ms
                    caPath: selfSignedCertUtils.getCaPath(), // 信任自签名证书
                    usingProtocol: http.HttpProtocol.HTTP1_1, // 可选，协议类型默认值由系统自动指定
                }, (err, data) => {
                if (!err && data.responseCode == 200) {
                    // data.result为HTTP响应内容，可根据业务需要进行解析
                    console.info('Result:' + JSON.stringify(data.result));
                    console.info('code:' + JSON.stringify(data.responseCode));
                    // data.header为HTTP响应头，可根据业务需要进行解析
                    console.info('header:' + JSON.stringify(data.header));
                    console.info('cookies:' + JSON.stringify(data.cookies)); // 8+
                    // 取消订阅HTTP响应头事件
                    // httpRequest.off('headersReceive');
                    // 当该请求使用完毕时，调用destroy方法主动销毁
                    httpRequest.destroy();
                    console.log('response', data)
                    let result = data.result as Record<string, Object>
                    if (result.code === 0) {
                        // 30ba6ab2d4d249d4ab9114a02a9850fc
                        let header = data.header as Record<string, Object>
                        let authToken: string = header['authtoken'] as string
                        if (!authToken) {
                            authToken = header['authToken'] as  string
                        }
                        if (authToken) {
                            this.authToken = authToken
                            let context = AppStorage.get<common.ApplicationContext>('context');
                            let preference = data_preferences.getPreferencesSync(context?.getApplicationContext(), {
                                name: 'wfcstore'
                            })
                            preference.putSync(this.authTokenStorageKey(), this.authToken)
                        }
                        resolve(result.result)
                    } else {
                        reject(new OrgServerError(result.code as number, result.message as string))
                    }
                } else {
                    console.info('error:' + JSON.stringify(err));
                    // 取消订阅HTTP响应头事件
                    httpRequest.off('headersReceive');
                    // 当该请求使用完毕时，调用destroy方法主动销毁。
                    httpRequest.destroy();
                    console.error('err', err)
                    reject(new OrgServerError(-1, err.message))
                }
            }
            )
        })
    }
}

let self = new OrgServer();

export default self


