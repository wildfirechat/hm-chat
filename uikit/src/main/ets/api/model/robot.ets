import Config from '@wfc/client/src/main/ets/config';
import UserInfo from '@wfc/client/src/main/ets/wfc/model/userInfo';

// 组织架构机器人。来自组织通讯录服务 /api/company/robots，
// 一个机器人可能同时挂在多个公司根组织下，展示与缓存时按 robotId 去重。
export default class Robot {
    companyId = 0;
    robotId = '';
    robotName = '';
    portraitUrl = '';
    sort = 0;
    createdAt = 0;

    public static fromRecord(record: Record<string, Object>): Robot {
        let robot = new Robot();
        let companyId = record['companyId'];
        let robotId = record['robotId'];
        let robotName = record['robotName'];
        let portraitUrl = record['portraitUrl'];
        let sort = record['sort'];
        let createdAt = record['createdAt'];

        robot.companyId = typeof companyId === 'number' ? companyId as number : 0;
        robot.robotId = typeof robotId === 'string' ? robotId as string : '';
        robot.robotName = typeof robotName === 'string' ? robotName as string : '';
        robot.portraitUrl = typeof portraitUrl === 'string' ? portraitUrl as string : '';
        robot.sort = typeof sort === 'number' ? sort as number : 0;
        robot.createdAt = typeof createdAt === 'number' ? createdAt as number : 0;
        return robot;
    }

    public toRecord(): Record<string, Object> {
        return {
            'companyId': this.companyId,
            'robotId': this.robotId,
            'robotName': this.robotName,
            'portraitUrl': this.portraitUrl,
            'sort': this.sort,
            'createdAt': this.createdAt
        } as Record<string, Object>;
    }

    public static toUserInfo(robot: Robot): UserInfo {
        let userInfo = new UserInfo();
        userInfo.uid = robot.robotId;
        userInfo.name = robot.robotName ? robot.robotName : robot.robotId;
        userInfo.displayName = robot.robotName ? robot.robotName : robot.robotId;
        userInfo.portrait = robot.portraitUrl ? robot.portraitUrl : Config.DEFAULT_PORTRAIT_URL;
        // 0 normal; 1 robot; 2 thing;
        userInfo.type = 1;
        userInfo.deleted = 0;
        return userInfo;
    }
}
