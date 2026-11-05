// 身份与作用域判定（纯函数，零 IO —— 便于单测 + 反向验证）。
//
// 现役 Stelarith-cloud/src/perms.js 的同口径移植：
//   · 静态 ADMIN_TOKEN 得到「系统身份」{uid:null, tenantBypass:true}（桌面端守得住密钥）。
//   · JWT / 票得到「人的身份」，带 tenantId + scopes（按班授权）。
// 关键：canAccess() 是**唯一**的租户比较入口；router / rest / gateway 一律调它，
// 不许各自写 `if (tenantId === ...)` —— 分散比较必漂移，漂移就是跨租户数据泄漏。

/** 从鉴权结果构造身份对象。 */
export function identityFromAuth(auth) {
  if (!auth || !auth.ok) return { uid: null, tenantId: null, scopes: null, tenantBypass: false, mode: 'none' };
  if (auth.mode === 'static')
    return { uid: null, tenantId: null, scopes: null, tenantBypass: true, mode: 'static' };
  // JWT / ticket：tenantId 必填，scopes 是 {classId: [权限词]} 或字符串数组
  return {
    uid: auth.uid ?? null,
    tenantId: auth.tenantId ?? null,
    scopes: auth.scopes ?? null,
    tenantBypass: false,
    mode: auth.mode || 'ticket',
  };
}

/** 系统身份（静态令牌）看全部；人的身份必须先同租户，再看班授权。 */
export function sameTenant(ident, tenantId) {
  if (ident.tenantBypass) return true;
  return !!ident.tenantId && String(ident.tenantId) === String(tenantId);
}

/**
 * 能否访问某个班的资源。
 * @param {object} ident      identityFromAuth 结果
 * @param {string} classId    目标班号
 * @param {{tenantId:string, scope?:string}} target
 */
export function canAccess(ident, classId, target = {}) {
  if (ident.tenantBypass) return true;
  if (!sameTenant(ident, target.tenantId ?? ident.tenantId)) return false;
  const scopes = ident.scopes;
  if (!scopes) return false;                                   // 人的身份没给 scopes = 默认拒绝
  const need = target.scope || 'device:view';
  if (Array.isArray(scopes)) return scopes.includes(need) || scopes.includes('*');
  if (scopes instanceof Set) return scopes.has(need) || scopes.has('*');
  if (scopes && typeof scopes === 'object') {
    const perClass = scopes[classId] || scopes['*'] || [];
    return perClass.includes(need) || perClass.includes('*');
  }
  return false;
}

/** 把一个设备列表按身份过滤（REST / devices 推送共用，杜绝两处各写一套）。 */
export function filterDevices(ident, devices) {
  return devices.filter((d) => canAccess(ident, d.class_id, {
    tenantId: d.school_id, scope: 'device:view',
  }));
}

/** 脱敏：受限身份剥掉 mac（现役 maskDevices 同口径）。 */
export function maskDevice(ident, d) {
  if (ident.tenantBypass) return { ...d };
  const { mac, ...rest } = d;
  return rest;
}
