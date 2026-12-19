import { connection } from '@kit.NetworkKit';
import { wifiManager } from '@kit.ConnectivityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { MicLogger } from '../utils/Logger';

// 网络快照：online 是否有默认网络；bearer 为 wifi/cellular/ethernet/unknown；
// quality 为 good/fair/weak。netOnline/netBearer/netQuality 由 StreamService 消费回调写入。
export interface NetSnapshot {
  online: boolean;
  bearer: string;
  quality: string;
}

// 网络质量评分：WiFi 按 RSSI（≥-60 优 / ≥-75 中 / 其余弱）；以太网评优；蜂窝或无法读取时评中。
// 串流期间的质量以丢包率为主，由 StreamService 合并判定。
export class NetInfoService {
  private static instance: NetInfoService | null = null;
  private static readonly WIFI_RSSI_GOOD: number = -60;
  private static readonly WIFI_RSSI_WEAK: number = -75;
  private static readonly POLL_INTERVAL_MS: number = 5000;

  private netConn: connection.NetConnection | null = null;
  private listener: (snapshot: NetSnapshot) => void = (): void => {};
  private pollTimer: number = -1;
  private lastSnapshot: NetSnapshot | null = null;
  private foreground: boolean = true;

  static getInstance(): NetInfoService {
    if (NetInfoService.instance === null) {
      NetInfoService.instance = new NetInfoService();
    }
    return NetInfoService.instance;
  }

  async getLocalIp(): Promise<string> {
    try {
      const netHandle = await connection.getDefaultNet();
      const properties = await connection.getConnectionProperties(netHandle);
      const address = this.pickAddress(properties);
      if (address !== null) {
        MicLogger.info(`本机网络地址: ${address}`);
      }
      return address !== null ? address : '未连接网络';
    } catch (error) {
      const err = error as BusinessError;
      MicLogger.warn(`获取本机网络信息失败: ${err.message}`);
      return '未连接网络';
    }
  }

  // 订阅网络状态（事件 + 5s RSSI 轮询双驱动，快照变化才回调），重复调用只换 listener 不会重复建连。
  startWatch(listener: (snapshot: NetSnapshot) => void): void {
    this.listener = listener;
    if (this.netConn === null) {
      this.netConn = connection.createNetConnection();
      this.netConn.on('netAvailable', (): void => {
        this.probeAndReport();
      });
      this.netConn.on('netLost', (): void => {
        this.reportOffline();
      });
      this.netConn.on('netUnavailable', (): void => {
        this.reportOffline();
      });
      this.netConn.on('netCapabilitiesChange', (): void => {
        this.probeAndReport();
      });
      this.netConn.register((error: BusinessError): void => {
        if (error) {
          MicLogger.warn(`网络监听注册失败: ${error.message}`);
        }
      });
      this.startPolling();
    }
    if (this.foreground) {
      this.probeAndReport();
    }
  }

  // 前后台切换，退后台时停掉 5s RSSI/能力轮询（仅保留系统网络事件驱动），
  // 避免熄屏期间周期唤醒；回前台立即补一次探测并恢复轮询。
  setForeground(foreground: boolean): void {
    if (this.foreground === foreground) {
      return;
    }
    this.foreground = foreground;
    if (!foreground) {
      this.stopPolling();
      return;
    }
    this.startPolling();
    if (this.netConn !== null) {
      this.probeAndReport();
    }
  }

  private startPolling(): void {
    if (this.netConn === null || this.pollTimer !== -1 || !this.foreground) {
      return;
    }
    this.pollTimer = setInterval((): void => {
      this.probeAndReport();
    }, NetInfoService.POLL_INTERVAL_MS);
  }

  private stopPolling(): void {
    if (this.pollTimer !== -1) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  stopWatch(): void {
    this.listener = (): void => {};
    this.stopPolling();
    const conn = this.netConn;
    if (conn !== null) {
      conn.unregister((error: BusinessError): void => {
        if (error) {
          MicLogger.warn(`网络监听注销失败: ${error.message}`);
        }
      });
      this.netConn = null;
    }
    this.lastSnapshot = null;
  }

  private async probeAndReport(): Promise<void> {
    const snapshot = await this.probe();
    this.report(snapshot);
  }

  private async probe(): Promise<NetSnapshot> {
    try {
      const netHandle = await connection.getDefaultNet();
      const capabilities = await connection.getNetCapabilities(netHandle);
      const bearer = this.bearerName(capabilities.bearerTypes);
      const quality = await this.rateQuality(bearer);
      return { online: true, bearer: bearer, quality: quality };
    } catch (error) {
      const err = error as BusinessError;
      MicLogger.warn(`网络探测失败: ${err.message}`);
      return { online: false, bearer: 'unknown', quality: 'weak' };
    }
  }

  private bearerName(bearerTypes: Array<connection.NetBearType>): string {
    for (let i = 0; i < bearerTypes.length; i++) {
      const bearer = bearerTypes[i];
      if (bearer === connection.NetBearType.BEARER_WIFI) {
        return 'wifi';
      }
      if (bearer === connection.NetBearType.BEARER_CELLULAR) {
        return 'cellular';
      }
      if (bearer === connection.NetBearType.BEARER_ETHERNET) {
        return 'ethernet';
      }
    }
    return 'unknown';
  }

  private async rateQuality(bearer: string): Promise<string> {
    if (bearer === 'wifi') {
      try {
        const linkedInfo = await wifiManager.getLinkedInfo();
        if (linkedInfo.rssi >= NetInfoService.WIFI_RSSI_GOOD) {
          return 'good';
        }
        if (linkedInfo.rssi >= NetInfoService.WIFI_RSSI_WEAK) {
          return 'fair';
        }
        return 'weak';
      } catch (error) {
        return 'fair';
      }
    }
    if (bearer === 'ethernet') {
      return 'good';
    }
    return 'fair';
  }

  private reportOffline(): void {
    this.report({ online: false, bearer: 'unknown', quality: 'weak' });
  }

  private report(snapshot: NetSnapshot): void {
    const last = this.lastSnapshot;
    if (last !== null && last.online === snapshot.online && last.bearer === snapshot.bearer &&
      last.quality === snapshot.quality) {
      return;
    }
    this.lastSnapshot = snapshot;
    MicLogger.info(`网络状态: online=${snapshot.online} bearer=${snapshot.bearer} quality=${snapshot.quality}`);
    this.listener(snapshot);
  }

  private pickAddress(properties: connection.ConnectionProperties): string | null {
    const linkAddresses = properties.linkAddresses;
    let ipv6: string | null = null;
    for (let i = 0; i < linkAddresses.length; i++) {
      const address = linkAddresses[i].address.address;
      if (address.includes('.')) {
        return address;
      }
      if (ipv6 === null && address.includes(':')) {
        ipv6 = address;
      }
    }
    return ipv6;
  }
}
