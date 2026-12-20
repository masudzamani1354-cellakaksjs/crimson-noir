// GET/PUT /v1/router — read and change the model order (KV `cfg:router`). Authenticated like every
// other /v1 route. PUT {order: ["model-id", ...]} stores the order; PUT {order: null} or [] resets
// to the default. Only catalog model ids are accepted (custom ids could silently never answer).

import { DEFAULT_ORDER, KV_KEYS, MODEL_CATALOG } from "./config";
import type { KVLike } from "./env";
import { errorBody, makeError } from "./errors";
import { loadModels, loadRouterState } from "./router";
import { recordKvWrite } from "./stats";

function catalogOut() {
  return MODEL_CATALOG.map((m) => ({
    id: m.id,
    label_fa: m.label_fa ?? m.id,
    est_limit: m.est_limit,
    rpm: m.rpm ?? null,
    scarce: !!m.scarce,
    endpoints: m.endpoints ?? null,
    timeout_ms: m.timeout_ms ?? null,
  }));
}

export async function routerConfigBody(kv: KVLike) {
  const models = await loadModels(kv);
  const state = await loadRouterState(kv);
  const custom = !!(await kv.get(KV_KEYS.router));
  return {
    order: models.map((m) => m.id),
    default_order: DEFAULT_ORDER,
    custom,
    catalog: catalogOut(),
    exhausted_until: state.exhausted,
  };
}

export async function handleRouterConfig(kv: KVLike, method: string, body: Record<string, unknown> | null, requestId: string) {
  if (method === "GET") return { status: 200, body: await routerConfigBody(kv) };
  if (method !== "PUT" && method !== "POST") {
    const e = makeError("bad_request", "method not allowed");
    e.message_fa = "متد درخواست مجاز نیست.";
    return { status: 405, body: errorBody(e, requestId) };
  }
  const bad = (msg: string) => {
    const e = makeError("bad_request", msg);
    e.message_fa = msg;
    return { status: 400, body: errorBody(e, requestId) };
  };
  if (!body) return bad("بدنهٔ درخواست JSON معتبر نیست.");
  const order = body.order;
  if (order === null || (Array.isArray(order) && order.length === 0) || body.reset === true) {
    await kv.delete(KV_KEYS.router);
    return { status: 200, body: await routerConfigBody(kv) };
  }
  if (!Array.isArray(order) || !order.every((x) => typeof x === "string")) return bad("order باید فهرستی از شناسهٔ مدل‌ها باشد.");
  const ids = [...new Set(order as string[])];
  const unknown = ids.filter((id) => !MODEL_CATALOG.some((m) => m.id === id));
  if (unknown.length) return bad(`مدل ناشناخته: ${unknown.join("، ")}`);
  if (ids.length > 12) return bad("حداکثر ۱۲ مدل.");
  if (!ids.some((id) => !MODEL_CATALOG.find((m) => m.id === id)!.scarce)) {
    return bad("دست‌کم یک مدل با سهمیهٔ روزانهٔ بالا (مثل 3.1 Flash-Lite) باید در فهرست باشد.");
  }
  await kv.put(KV_KEYS.router, JSON.stringify(ids));
  recordKvWrite();
  return { status: 200, body: await routerConfigBody(kv) };
}
