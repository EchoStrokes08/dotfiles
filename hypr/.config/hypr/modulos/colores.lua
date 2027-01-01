-- Paleta de Hyprland. NO edites los colores aquí:
--   · la paleta activa la escribe ~/.config/hypr/scripts/tema.sh en ~/.local/state/tema/hyprland.lua
--   · los colores Ayu originales están en ~/.config/tema/ayu/hyprland.lua
-- Nombres por función (como Paleta.qml): acento, acento2, exito, aviso, peligro + neutros.
-- Uso en otro módulo:  local c = require("modulos.colores")
--                      c.rgba("acento", "ee")  ->  "rgba(f19618ee)"

-- Respaldo Grafito Editorial, por si todavía no existe la paleta activa
local M = {
    fondo = "0f1114", texto = "eceff4", acento = "a9cbe8", acento2 = "d1bfe7",
    exito = "8ab58e", aviso = "d6b16a", peligro = "d97378", seleccion = "1f242c",
    gris = "a6afbe", borde = "2a303b", sobreAcento = "000000",
}

-- Archivos de estado anteriores a los nombres por función
local antiguos = { naranja = "acento", azul = "acento2", verde = "exito", amarillo = "aviso", rojo = "peligro" }

local activa = os.getenv("HOME") .. "/.local/state/tema/hyprland.lua"

-- Vuelve a leer la paleta activa (al cargar y cuando tema.sh la cambia en caliente)
function M.recargar()
    local ok, paleta = pcall(dofile, activa)
    if ok and type(paleta) == "table" then
        for nombre, hex in pairs(paleta) do M[antiguos[nombre] or nombre] = hex end
    end
end
M.recargar()

-- Arma "rgba(RRGGBBAA)". alpha en hex: "ff" = opaco, "00" = invisible
function M.rgba(nombre, alpha)
    return "rgba(" .. (M[nombre] or M.gris) .. (alpha or "ff") .. ")"
end

return M
