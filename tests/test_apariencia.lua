-- apariencia.lua y colores.lua fuera del compositor: un «hl» falso que guarda lo que se configura.
package.path = './hypr/.config/hypr/?.lua;' .. package.path
local llamadas = {}
local reglas_ws = {}
_G.hl = {
    config = function(t) llamadas[#llamadas + 1] = t end,
    workspace_rule = function(r) reglas_ws[r.workspace] = r end,
    window_rule = function() end,
}
require('modulos.apariencia')
assert(type(_G.colores_tema) == 'function', 'falta colores_tema para tema.sh')

local function buscar(ruta)
    for i = #llamadas, 1, -1 do
        local v = llamadas[i]
        for _, k in ipairs(ruta) do v = type(v) == 'table' and v[k] or nil end
        if v ~= nil then return v end
    end
end
local borde = buscar({ 'general', 'col', 'active_border' })
assert(type(borde) == 'string' and borde:match('^rgba%(%x%x%x%x%x%x%x%x%)$'), 'borde activo sólido inválido: ' .. tostring(borde))
local borde_inactivo = buscar({ 'general', 'col', 'inactive_border' })
assert(type(borde_inactivo) == 'string' and borde_inactivo:match('^rgba%(%x%x%x%x%x%x%x%x%)$'), 'borde inactivo sólido inválido: ' .. tostring(borde_inactivo))
assert(buscar({ 'decoration', 'shadow', 'color' }):match('^rgba%('), 'sombra sin color')
assert(buscar({ 'general', 'border_size' }) == 1)

-- En caliente: solo colores, nada de tamaños ni efectos
local antes = #llamadas
_G.colores_tema()
assert(#llamadas == antes + 1, 'colores_tema debe hacer una sola llamada a hl.config')
local t = llamadas[#llamadas]
assert(t.general.border_size == nil and t.decoration.blur == nil, 'colores_tema toca algo más que colores')

-- Nombres por función y tokens editoriales
local c = require('modulos.colores')
for _, n in ipairs({ 'acento', 'acento2', 'exito', 'aviso', 'peligro', 'fondo', 'texto', 'seleccion', 'gris', 'borde', 'sobreAcento' }) do
    assert(type(c[n]) == 'string' and #c[n] == 6, 'color sin definir: ' .. n)
end
-- Smart gaps: una sola ventana conserva solo la separación superior
local top_esperado = require('modulos.politicas').base.general.gaps_out.top
for _, ws in ipairs({ 'w[tv1]', 'f[1]' }) do
    local r = reglas_ws[ws]
    assert(type(r) == 'table', 'falta regla de workspace para ' .. ws)
    assert(r.gaps_in == 0, ws .. ' debe tener gaps_in = 0')
    assert(type(r.gaps_out) == 'table'
        and r.gaps_out.top == top_esperado
        and r.gaps_out.right == 0
        and r.gaps_out.bottom == 0
        and r.gaps_out.left == 0,
        ws .. ' debe tener gaps_out = { top = ' .. tostring(top_esperado) .. ', right = 0, bottom = 0, left = 0 }')
end

print('apariencia: ok')
