local server_mod = require('http.server')
local client = require('http.client')
local clock = require('clock')

local ORIGIN = os.getenv('ORIGIN') or 'http://origin:80'
local TTL = tonumber(os.getenv('TTL_SECONDS')) or 300

box.cfg{}

-- кеш: ключ -> ответ origin; просроченные записи удаляются лениво при обращении
box.once('init', function()
    local sp = box.schema.space.create('entries')
    sp:format({
        {'k', 'string'},
        {'status', 'unsigned'},
        {'ctype', 'string'},
        {'data', 'string'},
        {'saved_at', 'number'},
    })
    sp:create_index('primary', {parts = {'k'}})
end)

local function respond(status, ctype, data, state, headers)
    local h = {['content-type'] = ctype, ['x-cache'] = state}
    for name, value in pairs(headers or {}) do h[name] = value end
    return {status = status, headers = h, body = data}
end

local function on_request(req)
    -- кешируем только GET, остальные методы не поддерживаем
    if req.method ~= 'GET' then
        return respond(405, 'text/plain', 'only GET is cached\n', 'BYPASS')
    end

    local k = req.path
    if req.query and req.query ~= '' then k = k .. '?' .. req.query end
    local now = clock.time()

    local row = box.space.entries:get(k)
    if row then
        local age = now - row.saved_at
        if age < TTL then
            return respond(row.status, row.ctype, row.data, 'HIT', {
                ['age'] = tostring(math.floor(age)),
                ['cache-control'] = 'max-age=' .. math.floor(TTL - age),
            })
        end
        box.space.entries:delete(k)   -- запись устарела
    end

    local ok, resp = pcall(client.get, ORIGIN .. k, {timeout = 5})
    if not ok or resp == nil then
        return respond(502, 'text/plain', 'origin unavailable\n', 'BYPASS')
    end

    local ctype = (resp.headers and resp.headers['content-type']) or 'text/plain'
    local data = resp.body or ''

    if resp.status ~= 200 then
        return respond(resp.status, ctype, data, 'BYPASS')
    end

    box.space.entries:replace({k, 200, ctype, data, now})
    return respond(200, ctype, data, 'MISS', {
        ['age'] = '0',
        ['cache-control'] = 'max-age=' .. TTL,
    })
end

local app = server_mod.new('0.0.0.0', 8080, {log_requests = true})
app:route({path = '/'}, on_request)
app:route({path = '/*any'}, on_request)
app:start()
