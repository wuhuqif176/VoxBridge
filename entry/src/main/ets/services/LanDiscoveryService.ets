import { common } from '@kit.AbilityKit';
import { mdns } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { MicLogger } from 'common';

// 局域网自动发现：通过 mDNS 搜索 MicYou 桌面端的 `_micyou._tcp` 与 VoxBridge 接收端的 `_harmonymic._tcp`；
// serviceFound 未携带地址时调用 resolveLocalService 解析 IP。
export interface DiscoveredDevice {
  id: string;
  name: string;
  ip: string;
  port: number;
  kind: string;
  serviceType: string;
}

export type DiscoveryListener = (devices: DiscoveredDevice[], scanning: boolean) => void;

interface DiscoveryWatch {
  type: string;
  service: mdns.DiscoveryService;
}

export class LanDiscoveryService {
  private static instance: LanDiscoveryService | null = null;
  private watches: DiscoveryWatch[] = [];
  private devices: DiscoveredDevice[] = [];
  private listener: DiscoveryListener | null = null;
  private context: common.UIAbilityContext | null = null;
  private scanning: boolean = false;
  private session: number = 0;

  static getInstance(): LanDiscoveryService {
    if (LanDiscoveryService.instance === null) {
      LanDiscoveryService.instance = new LanDiscoveryService();
    }
    return LanDiscoveryService.instance;
  }

  start(context: common.UIAbilityContext, listener: DiscoveryListener): void {
    this.stopWatches();
    this.session += 1;
    const session = this.session;
    this.context = context;
    this.listener = listener;
    this.devices = [];
    this.scanning = true;
    this.emit();
    const types: string[] = ['_micyou._tcp', '_harmonymic._tcp'];
    for (let i = 0; i < types.length; i++) {
      const type = types[i];
      try {
        const service = mdns.createDiscoveryService(context, type);
        service.on('serviceFound', (info: mdns.LocalServiceInfo): void => {
          this.handleFound(session, type, info);
        });
        service.on('serviceLost', (info: mdns.LocalServiceInfo): void => {
          this.handleLost(session, type, info);
        });
        service.startSearchingMDNS();
        this.watches.push({ type: type, service: service });
        MicLogger.info(`局域网发现已启动: ${type}`);
      } catch (error) {
        const err = error as BusinessError;
        MicLogger.warn(`局域网发现启动失败 (${type}): code=${err.code} ${err.message}`);
      }
    }
  }

  stop(): void {
    this.session += 1;
    this.stopWatches();
    this.listener = null;
    this.context = null;
  }

  private stopWatches(): void {
    for (let i = 0; i < this.watches.length; i++) {
      const service = this.watches[i].service;
      try {
        service.stopSearchingMDNS();
        service.off('serviceFound');
        service.off('serviceLost');
      } catch (error) {
        const err = error as BusinessError;
        MicLogger.warn(`停止局域网发现异常: ${err.message}`);
      }
    }
    this.watches = [];
    this.scanning = false;
    this.devices = [];
  }

  private handleFound(session: number, type: string, info: mdns.LocalServiceInfo): void {
    if (session !== this.session) {
      return;
    }
    const kind = type === '_micyou._tcp' ? 'micyou' : 'harmonymic';
    const fallbackPort = kind === 'micyou' ? 9123 : 9000;
    const port = info.port !== undefined && info.port > 0 ? info.port : fallbackPort;
    const address = info.host !== undefined ? info.host.address : '';
    if (address.length > 0 && address !== '0.0.0.0') {
      this.upsert(session, type, info.serviceName, address, port, kind);
      return;
    }
    const ctx = this.context;
    if (ctx === null) {
      return;
    }
    mdns.resolveLocalService(ctx, info).then((resolved: mdns.LocalServiceInfo): void => {
      if (session !== this.session) {
        return;
      }
      const resolvedAddr = resolved.host !== undefined ? resolved.host.address : '';
      const resolvedPort = resolved.port !== undefined && resolved.port > 0 ? resolved.port : port;
      if (resolvedAddr.length > 0) {
        this.upsert(session, type, info.serviceName, resolvedAddr, resolvedPort, kind);
      }
    }).catch((error: BusinessError): void => {
      MicLogger.warn(`解析发现设备失败 (${info.serviceName}): ${error.message}`);
    });
  }

  private handleLost(session: number, type: string, info: mdns.LocalServiceInfo): void {
    if (session !== this.session) {
      return;
    }
    const next: DiscoveredDevice[] = [];
    for (let i = 0; i < this.devices.length; i++) {
      const dev = this.devices[i];
      if (!(dev.serviceType === type && dev.id.indexOf(info.serviceName) >= 0)) {
        next.push(dev);
      }
    }
    if (next.length !== this.devices.length) {
      this.devices = next;
      this.emit();
    }
  }

  private displayName(serviceName: string, kind: string): string {
    if (kind === 'micyou') {
      const left = serviceName.indexOf('(');
      const right = serviceName.indexOf(')');
      if (left >= 0 && right > left + 1) {
        return `MicYou · ${serviceName.substring(left + 1, right)}`;
      }
      return serviceName.length > 0 ? serviceName : 'MicYou 桌面端';
    }
    return serviceName.length > 0 ? serviceName : 'VoxBridge 接收端';
  }

  private upsert(session: number, type: string, serviceName: string, address: string, port: number,
    kind: string): void {
    if (session !== this.session) {
      return;
    }
    const id = `${type}|${serviceName}|${address}`;
    const dev: DiscoveredDevice = {
      id: id,
      name: this.displayName(serviceName, kind),
      ip: address,
      port: port,
      kind: kind,
      serviceType: type
    };
    let updated = false;
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].id === id) {
        this.devices[i] = dev;
        updated = true;
        break;
      }
    }
    if (!updated) {
      this.devices.push(dev);
      MicLogger.info(`发现设备: ${dev.name} ${dev.ip}:${dev.port} (${dev.kind})`);
    }
    this.emit();
  }

  private emit(): void {
    const cb = this.listener;
    if (cb !== null) {
      cb(this.devices.slice(), this.scanning);
    }
  }
}
