-- PuRE-PROXY / Premium Core
-- Bagian komputasi mandiri dari SlowBox. UI akan dibuat terpisah.
-- Semua angka berasal dari input pemanggil; modul ini tidak mengakses game,
-- inventori, jaringan, executor, atau melakukan aksi pada pemain/barang.
-- Kompatibel dengan Lua dan Luau.

local Proxy = { Version = "0.1.0" }

local MAX_AMOUNT = 1000000000000
local WL_PER_DL = 100
local WL_PER_BGL = 10000

local function trim(value)
    return (tostring(value):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function finite(value)
    if type(value) ~= "number" and type(value) ~= "string" then return nil end
    local n = tonumber(value)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then return nil end
    return n
end

local function amount(value)
    local n = finite(value)
    if n == nil or n < 0 or n > MAX_AMOUNT or n ~= math.floor(n) then
        return nil
    end
    return n
end

-- Saldo: terima jumlah WL, DL, BGL secara manual.
-- Hasil: wl, dl, bgl, total (dalam satuan WL).
function Proxy.balance(wl, dl, bgl)
    wl, dl, bgl = amount(wl), amount(dl), amount(bgl)
    if wl == nil or dl == nil or bgl == nil then
        return nil, "Jumlah lock harus bilangan bulat nonnegatif"
    end
    local total = wl + dl * WL_PER_DL + bgl * WL_PER_BGL
    if total > MAX_AMOUNT then return nil, "Total saldo terlalu besar" end
    return { wl = wl, dl = dl, bgl = bgl, total = total }
end

function Proxy.formatBalance(wl, dl, bgl)
    local saldo, err = Proxy.balance(wl, dl, bgl)
    if not saldo then return nil, err end
    return ("BGL %d | DL %d | WL %d\nTotal %d WL"):format(
        saldo.bgl, saldo.dl, saldo.wl, saldo.total
    )
end

-- Parsing persentase manual, termasuk format Indonesia (10,5%).
function Proxy.parseTax(value)
    if type(value) ~= "number" and type(value) ~= "string" then
        return nil, "Tax harus angka 0-100"
    end
    local raw = trim(value):gsub("%%%s*$", ""):gsub(",", ".")
    local n = finite(trim(raw))
    if n == nil or n < 0 or n > 100 then
        return nil, "Tax harus angka 0-100"
    end
    return n
end

-- Kalkulator pembagian pot/tax. Tidak mengirim atau memindahkan barang.
-- Formula pembulatan mengikuti script lama; paid bersifat opsional.
function Proxy.payout(pot, tax, paid)
    pot = amount(pot)
    if paid == nil then paid = 0 end
    paid = amount(paid)
    if pot == nil or paid == nil then
        return nil, "Pot dan paid harus bilangan bulat nonnegatif"
    end
    local rate, err = Proxy.parseTax(tax)
    if rate == nil then return nil, err end
    local pay = math.floor(pot * (100 - rate) / 100 + 1e-9)
    return { pot = pot, tax = rate, pay = pay, cut = pot - pay,
        paid = paid, due = math.max(0, pay - paid) }
end

-- Kalkulasi REME berdasarkan angka input manual.
-- Aturan asli: 0,19,28 -> 0; 29 -> 1; lainnya reduksi digit.
function Proxy.reme(value)
    local n = finite(value)
    if n == nil or math.abs(n) > MAX_AMOUNT then
        return nil, "Masukkan angka yang valid"
    end
    n = math.abs(math.floor(n))
    if n == 0 or n == 19 or n == 28 then return 0 end
    if n == 29 then return 1 end
    while n > 9 do
        local sum = 0
        while n > 0 do
            sum = sum + n % 10
            n = math.floor(n / 10)
        end
        n = sum
    end
    return n
end

-- Parser input lokal untuk UI yang akan dibuat. Hanya perintah kalkulator;
-- tidak mengeksekusi perintah atau mengambil alih chat game.
local COMMANDS = { balance = true, reme = true, tax = true, pot = true }

function Proxy.parseCommand(value)
    if type(value) ~= "string" then return nil, "Masukkan teks perintah" end
    local name, args = trim(value):match("^/([%a]+)%s+(.*)$")
    if not name then name = trim(value):match("^/([%a]+)$") end
    if not name then return nil, "Format perintah tidak valid" end
    name = name:lower()
    if not COMMANDS[name] then return nil, "Perintah tidak tersedia" end
    return { name = name, args = trim(args or "") }
end

return Proxy
