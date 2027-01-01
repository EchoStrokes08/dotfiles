-- Animaciones secas y rápidas para 60 Hz (Grafito Editorial · sin rebote ni overshoot)
-- Curvas bezier ease-out limpias; speed = décimas de segundo (~120–180 ms).

hl.curve("editorialOut",  { type = "bezier", points = { {0.16, 1},   {0.3, 1}  } })
hl.curve("editorialFast", { type = "bezier", points = { {0.2, 0.9},  {0.25, 1} } })
hl.curve("linear",        { type = "bezier", points = { {0, 0},      {1, 1}    } })

-- { leaf, speed, curva, estilo?, enabled? }
local animaciones = {
    { "global",              1.6, "editorialOut",  nil,                 true  },
    { "border",              1.5, "editorialOut",  nil,                 true  },
    { "borderangle",         1.0, "linear",        nil,                 false },
    { "windows",             1.7, "editorialOut",  nil,                 true  },
    { "windowsIn",           1.6, "editorialOut",  "popin 92%",         true  },
    { "windowsOut",          1.3, "editorialFast", "popin 94%",         true  },
    { "fadeIn",              1.4, "editorialFast", nil,                 true  },
    { "fadeOut",             1.2, "editorialFast", nil,                 true  },
    { "fade",                1.5, "editorialFast", nil,                 true  },
    { "layers",              1.6, "editorialOut",  nil,                 true  },
    { "layersIn",            1.5, "editorialOut",  "fade",              true  },
    { "layersOut",           1.2, "editorialFast", "fade",              true  },
    { "fadeLayersIn",        1.4, "editorialFast", nil,                 true  },
    { "fadeLayersOut",       1.2, "editorialFast", nil,                 true  },
    { "workspaces",          1.8, "editorialOut",  "slidefade 10%",     true  },
    { "workspacesIn",        1.8, "editorialOut",  "slidefade 10%",     true  },
    { "workspacesOut",       1.8, "editorialOut",  "slidefade 10%",     true  },
    { "specialWorkspace",    1.7, "editorialOut",  "slidefadevert 14%", true  },
    { "specialWorkspaceIn",  1.7, "editorialOut",  "slidefadevert 14%", true  },
    { "specialWorkspaceOut", 1.3, "editorialFast", "slidefadevert 10%", true  },
    { "zoomFactor",          2.5, "editorialOut",  nil,                 true  },
}

for _, a in ipairs(animaciones) do
    local leaf, speed, curva, estilo, enabled = a[1], a[2], a[3], a[4], a[5]
    hl.animation({ leaf = leaf, enabled = enabled, speed = speed, bezier = curva, style = estilo })
end

-- ---------- Animaciones por TIPO de ventana o capa ----------
-- Lo de arriba son las animaciones generales. El ESTILO se puede cambiar por ventana o por capa con
-- una regla (campo "animation"); están al final de reglas.lua:
--   · diálogos, contraseña de admin, selector de archivos → "gnomed" (se despliegan en vertical)
--   · Picture-in-Picture → entra deslizando desde la derecha
--   · barra → baja desde arriba · notificaciones → entran desde la derecha
--   · paneles de Quickshell → sin animación de Hyprland (ya se animan ellos en QML; dos a la vez se ve lento)
--   · selección de región para capturas → sin animación (aparece al instante y no sale en la captura)
