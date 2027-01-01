-- Neovim — config base para aprender (Neovim 0.12, un solo archivo)
-- Abrir este archivo:  nvim ~/.config/nvim/init.lua      Recargar: reinicia nvim
-- Es Lua, igual que hyprland.lua: vim.opt = opciones, vim.keymap.set = atajos.

-- ── Opciones ────────────────────────────────────────────────────────────
vim.g.mapleader = " "              -- <leader> = Espacio (prefijo de tus atajos)
local o = vim.opt
o.number = true                    -- números de línea
o.relativenumber = true            -- …relativos: "5j" baja 5 sin contar
o.cursorline = true                -- resalta la línea del cursor
o.termguicolors = true             -- colores de 24 bits (los de Ayu)
o.mouse = "a"                      -- ratón en todos los modos
o.clipboard = "unnamedplus"        -- y/p usan el portapapeles del sistema (wl-copy)
o.expandtab = true                 -- Tab inserta espacios…
o.shiftwidth = 4                   -- …4 por nivel
o.tabstop = 4
o.ignorecase = true                -- buscar sin distinguir mayúsculas…
o.smartcase = true                 -- …salvo que escribas alguna
o.scrolloff = 8                    -- deja 8 líneas de margen al desplazarte
o.signcolumn = "yes"
o.undofile = true                  -- deshacer incluso tras cerrar el archivo
o.showmode = false                 -- el modo ya lo muestra lualine

-- ── Plugins (vim.pack: el gestor integrado de Neovim 0.12+) ───────────────
vim.pack.add({
    "https://github.com/nvim-lualine/lualine.nvim", -- barra de estado
})

-- ── Tema dinámico Grafito Editorial (~/.local/state/tema/nvim.lua) ───────
local respaldo_tema = {
    claro       = false,
    fondo       = "#0f1114",
    superficie  = "#16191e",
    elevada     = "#1c2027",
    seleccion   = "#1f242c",
    borde       = "#2a303b",
    texto       = "#eceff4",
    secundario  = "#c2c7d0",
    comentario  = "#7a8596",
    acento      = "#a9cbe8",
    acento2     = "#d1bfe7",
    exito       = "#8ab58e",
    aviso       = "#d6b16a",
    peligro     = "#d97378",
    cian        = "#7cb5b0",
    sobreAcento = "#0f1114",
}

local function cargar_paleta_orion()
    local ruta = vim.fn.expand("~/.local/state/tema/nvim.lua")
    local ok, datos = pcall(dofile, ruta)
    if ok and type(datos) == "table" and datos.fondo then return datos end
    return respaldo_tema
end

local function aplicar_tema_orion()
    local p = cargar_paleta_orion()
    vim.opt.background = p.claro and "light" or "dark"
    vim.cmd("highlight clear")
    if vim.fn.exists("syntax_on") == 1 then vim.cmd("syntax reset") end
    vim.g.colors_name = "grafito-editorial"

    local hl = vim.api.nvim_set_hl
    local grupos = {
        -- Superficies y cromo (fondo transparente para fundirse con Kitty 0.92)
        Normal       = { fg = p.texto, bg = "NONE" },
        NormalNC     = { fg = p.secundario, bg = "NONE" },
        SignColumn   = { bg = "NONE" },
        FoldColumn   = { fg = p.comentario, bg = "NONE" },
        NormalFloat  = { fg = p.texto, bg = p.superficie },
        FloatBorder  = { fg = p.borde, bg = p.superficie },
        FloatTitle   = { fg = p.acento, bg = p.superficie, bold = true },
        WinSeparator = { fg = p.borde, bg = "NONE" },
        VertSplit    = { fg = p.borde, bg = "NONE" },
        StatusLine   = { fg = p.texto, bg = p.superficie },
        StatusLineNC = { fg = p.comentario, bg = p.fondo },
        CursorLine   = { bg = p.superficie },
        CursorColumn = { bg = p.superficie },
        CursorLineNr = { fg = p.acento, bold = true },
        LineNr       = { fg = p.comentario },
        ColorColumn  = { bg = p.superficie },
        Visual       = { bg = p.seleccion },
        Search       = { fg = p.sobreAcento, bg = p.acento },
        IncSearch    = { fg = p.sobreAcento, bg = p.aviso },
        MatchParen   = { fg = p.acento, bg = p.seleccion, bold = true },
        Pmenu        = { fg = p.texto, bg = p.superficie },
        PmenuSel     = { fg = p.texto, bg = p.seleccion, bold = true },
        PmenuSbar    = { bg = p.superficie },
        PmenuThumb   = { bg = p.borde },
        NonText      = { fg = p.borde },
        SpecialKey   = { fg = p.borde },
        Directory    = { fg = p.acento, bold = true },
        Title        = { fg = p.acento, bold = true },
        ErrorMsg     = { fg = p.peligro, bold = true },
        WarningMsg   = { fg = p.aviso, bold = true },

        -- Sintaxis editorial descansada
        Comment      = { fg = p.comentario, italic = true },
        Constant     = { fg = p.aviso },
        String       = { fg = p.exito },
        Character    = { fg = p.exito },
        Number       = { fg = p.aviso },
        Boolean      = { fg = p.aviso },
        Float        = { fg = p.aviso },
        Identifier   = { fg = p.texto },
        Function     = { fg = p.acento },
        Statement    = { fg = p.acento2 },
        Conditional  = { fg = p.acento2 },
        Repeat       = { fg = p.acento2 },
        Operator     = { fg = p.secundario },
        Keyword      = { fg = p.acento2 },
        PreProc      = { fg = p.acento2 },
        Type         = { fg = p.cian },
        Special      = { fg = p.acento },
        Delimiter    = { fg = p.secundario },
        Error        = { fg = p.peligro },
        Todo         = { fg = p.sobreAcento, bg = p.aviso, bold = true },

        -- Tree-sitter
        ["@comment"]     = { link = "Comment" },
        ["@keyword"]     = { link = "Keyword" },
        ["@function"]    = { link = "Function" },
        ["@method"]      = { link = "Function" },
        ["@string"]      = { link = "String" },
        ["@number"]      = { link = "Number" },
        ["@boolean"]     = { link = "Boolean" },
        ["@type"]        = { link = "Type" },
        ["@variable"]    = { fg = p.texto },
        ["@property"]    = { fg = p.secundario },
        ["@punctuation"] = { fg = p.secundario },
        ["@operator"]    = { fg = p.secundario },

        -- Diagnósticos y diff
        DiagnosticError = { fg = p.peligro },
        DiagnosticWarn  = { fg = p.aviso },
        DiagnosticInfo  = { fg = p.acento },
        DiagnosticHint  = { fg = p.cian },
        DiffAdd         = { bg = p.claro and "#e3ede5" or "#19241c" },
        DiffChange      = { bg = p.claro and "#e4ebf2" or "#19212a" },
        DiffDelete      = { fg = p.peligro, bg = p.claro and "#f2e4e5" or "#26181a" },
    }
    for nombre, spec in pairs(grupos) do
        hl(0, nombre, spec)
    end

    local ok_ll, lualine = pcall(require, "lualine")
    if ok_ll then
        local tema_ll = {
            normal   = { a = { fg = p.sobreAcento, bg = p.acento, gui = "bold" }, b = { fg = p.texto, bg = p.seleccion }, c = { fg = p.secundario, bg = p.superficie } },
            insert   = { a = { fg = p.sobreAcento, bg = p.exito, gui = "bold" },  b = { fg = p.texto, bg = p.seleccion }, c = { fg = p.secundario, bg = p.superficie } },
            visual   = { a = { fg = p.sobreAcento, bg = p.acento2, gui = "bold" },b = { fg = p.texto, bg = p.seleccion }, c = { fg = p.secundario, bg = p.superficie } },
            replace  = { a = { fg = p.sobreAcento, bg = p.peligro, gui = "bold" },b = { fg = p.texto, bg = p.seleccion }, c = { fg = p.secundario, bg = p.superficie } },
            command  = { a = { fg = p.sobreAcento, bg = p.aviso, gui = "bold" },  b = { fg = p.texto, bg = p.seleccion }, c = { fg = p.secundario, bg = p.superficie } },
            inactive = { a = { fg = p.comentario, bg = p.superficie },            b = { fg = p.comentario, bg = p.superficie }, c = { fg = p.comentario, bg = p.fondo } },
        }
        lualine.setup({
            options = {
                theme = tema_ll,
                section_separators   = { left = "", right = "" },
                component_separators = { left = "│", right = "│" },
                globalstatus = true,
            },
            sections = {
                lualine_a = { "mode" },
                lualine_b = { { "branch", fmt = function(s) return #s > 18 and (s:sub(1, 17) .. "…") or s end }, "diff" },
                lualine_c = { { "filename", path = 0 } },
                lualine_x = { "filetype" },
                lualine_y = { "progress" },
                lualine_z = { "location" },
            },
        })
    end
end

aplicar_tema_orion()
vim.api.nvim_create_user_command("OrionTema", aplicar_tema_orion, { desc = "Recargar paleta Grafito Editorial" })
vim.api.nvim_create_autocmd("FocusGained", { callback = aplicar_tema_orion })
vim.api.nvim_create_autocmd("Signal", { pattern = "SIGUSR1", callback = vim.schedule_wrap(aplicar_tema_orion) })

-- ── Atajos ──────────────────────────────────────────────────────────────
local map = vim.keymap.set
map("n", "<leader>w", "<cmd>write<cr>",  { desc = "Guardar" })
map("n", "<leader>q", "<cmd>quit<cr>",   { desc = "Salir" })
map("n", "<Esc>",     "<cmd>nohlsearch<cr>", { desc = "Quitar resaltado de búsqueda" })
map("n", "<leader>e", "<cmd>Explore<cr>", { desc = "Explorador de archivos (netrw)" })
map("v", "J", ":m '>+1<cr>gv=gv",        { desc = "Mover selección abajo" })
map("v", "K", ":m '<-2<cr>gv=gv",        { desc = "Mover selección arriba" })

-- Parpadeo naranja al copiar (y), para ver qué se copió
vim.api.nvim_create_autocmd("TextYankPost", {
    callback = function() vim.hl.on_yank({ timeout = 200 }) end,
})
