-- Coordinación del escritorio con los ajustes de energía sin usar la sesión gráfica.
package.path = './hypr/.config/hypr/?.lua;' .. package.path
local getenv = os.getenv
local runtime = os.tmpname()
os.remove(runtime)
assert(os.execute('mkdir ' .. string.format('%q', runtime)))
os.getenv = function(k)
    if k == 'XDG_RUNTIME_DIR' then return runtime end
    if k == 'HYPRLAND_INSTANCE_SIGNATURE' then return 'prueba' end
    return getenv(k)
end
local ventanas, ordenes = {}, {}
package.loaded['modulos.programas'] = { mainMod = 'SUPER' }
hl = {
    get_windows = function() return ventanas end,
    get_active_workspace = function() return { id = 3 } end,
    get_monitors = function() return {{ name = 'eDP-1' }} end,
    config = function() end,
    exec_cmd = function(cmd) ordenes[#ordenes + 1] = cmd end,
    bind = function() end,
    timer = function() end,
    dsp = { exec_cmd = function() return function() end end },
}
local c = require('modulos.escritorio')
local function estado(clave)
    local f = assert(io.open(runtime .. '/hypr-escritorio-prueba.state'))
    local texto = f:read('a')
    f:close()
    return texto:match(clave .. '=([^\n]*)\n')
end
local function contar(texto)
    local n = 0
    for _, cmd in ipairs(ordenes) do
        if cmd:find(texto, 1, true) then n = n + 1 end
    end
    return n
end
c.sincronizar()
assert(contar('fin escritorio') == 1)
ventanas = {{class='steam_app_322170', address='juego1'}}
c.ventanas_cambiaron()
assert(c.juego_activo())
assert(estado('juego_ventanas') == 'juego1')
assert(contar('inicio escritorio') == 1)
ventanas[2] = {class='org.vinegarhq.Sober', address='juego2'}
c.ventanas_cambiaron()
assert(contar('inicio escritorio') == 1, 'no debe reaplicar al abrir otro juego')
assert(estado('juego_ventanas') == 'juego1,juego2')
c.ventanas_cambiaron('juego1')
assert(c.juego_activo(), 'el otro juego sigue abierto')
assert(estado('juego_ventanas') == 'juego2', 'debe quitar solo la ventana cerrada')
ventanas = {{class='org.vinegarhq.Sober', address='juego2'}}
c.ventanas_cambiaron('juego2')
assert(not c.juego_activo())
assert(estado('juego_ventanas') == '')
assert(contar('fin escritorio') == 2)
ventanas = {{class='navegador', address='otra'}}
c.ventanas_cambiaron()
assert(contar('fin escritorio') == 2, 'una ventana normal no reaplica ajustes')
c.juego('si')
assert(c.juego_activo() and contar('inicio escritorio') == 2)
assert(estado('juego_espacio_manual') == '3', 'modo manual solo en su espacio inicial')
c.juego('automatico')
assert(not c.juego_activo() and contar('fin escritorio') == 3)
assert(estado('juego_espacio_manual') == '')
-- Si se activó manual ('si') antes de abrir el juego, al cerrar el juego vuelve solo a 'automatico'
ventanas = {}
c.ventanas_cambiaron()
c.juego('si')
assert(c.juego_activo() and estado('juego') == 'si')
ventanas = {{class='steam_app_322170', address='juego3'}}
c.ventanas_cambiaron()
assert(c.juego_activo() and estado('juego_ventanas') == 'juego3')
ventanas = {}
c.ventanas_cambiaron()
assert(not c.juego_activo())
assert(estado('juego') == 'automatico', 'al cerrar el juego debe volver a automatico')
assert(estado('juego_espacio_manual') == '')
-- Si se desactivó manual ('no') con un juego abierto, al cerrar el juego vuelve solo a 'automatico'
ventanas = {{class='org.vinegarhq.Sober', address='juego4'}}
c.ventanas_cambiaron()
assert(c.juego_activo())
c.juego('no')
assert(not c.juego_activo() and estado('juego') == 'no')
ventanas = {}
c.ventanas_cambiaron()
assert(estado('juego') == 'automatico', 'al cerrar juego desactivado manualmente debe volver a automatico')
-- alternar_juego sin juego abierto alterna si -> automatico (no deja 'no' pegado)
c.alternar_juego()
assert(estado('juego') == 'si' and c.juego_activo())
c.alternar_juego()
assert(estado('juego') == 'automatico' and not c.juego_activo())
local recargas = contar('pkill -USR1')
c.perfil('lectura')
assert(estado('perfil') == 'lectura' and contar('pkill -USR1') == recargas + 1)
c.sincronizar()
assert(contar('pkill -USR1') == recargas + 1)
os.remove(runtime .. '/hypr-escritorio-prueba.state')
os.remove(runtime)
print('Modo juego: activación, varios juegos, restauración y control manual correctos')
