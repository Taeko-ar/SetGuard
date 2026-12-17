-- Text in the game's language: Spanish (Spain and Mexico) or English. L["English text"] gives the text to show;
-- a text missing here stays in English.

local _, ns = ...

local es = {
  ["is in your equipment set: |cffffd100%s|r"] = "está en tu conjunto de equipamiento: |cffffd100%s|r",
  ["is on your SetGuard list"] = "está en tu lista de SetGuard",
  ["%s %s\n\nSell it?"] = "%s %s\n\n¿Venderlo?",
  ["sell %s"] = "vender %s",
  ["not sold: the item moved, or the merchant's own tab isn't open."] =
    "no vendido: el objeto se movió o la pestaña del mercader no está abierta.",
  ["Type \"%s\" to continue deleting %s."] = "Escribe \"%s\" para seguir destruyendo %s.",
  ["Continue"] = "Continuar",
  ["Type \"%s\" to %s."] = "Escribe \"%s\" para %s.",
  ["%s %s\n\nDelete it?"] = "%s %s\n\n¿Destruirlo?",
  ["%s\n\nTrade it?"] = "%s\n\n¿Comerciarlo?",
  ["%s\n\nTrade them?"] = "%s\n\n¿Comerciarlos?",
  ["trade it"] = "comerciarlo",
  ["trade these items"] = "comerciar estos objetos",
  ["not traded: the items changed, or the trade closed."] = "no comerciado: los objetos cambiaron o el comercio se cerró.",
  ["%s %s\n\nDisenchant it? After you confirm, click the same way again."] =
    "%s %s\n\n¿Desencantarlo? Después de confirmar, haz el mismo clic otra vez.",
  ["disenchant %s"] = "desencantar %s",
  ["click the same way again to disenchant %s."] = "haz el mismo clic otra vez para desencantar %s.",
  ["Disenchanting %s! Move to cancel."] = "¡Desencantando %s! Muévete para cancelar.",
  ["not disenchanted: Disenchant was cancelled."] = "no desencantado: se canceló Desencantar.",
  ["Item %s"] = "Objeto %s",
  ["by name"] = "por nombre",
  ["In your bags"] = "En tus bolsas",
  ["Protected"] = "Protegidos",
  ["Type item names or IDs to protect, then press Enter. Separate them with ;"] =
    "Escribe nombres o IDs de objetos a proteger y presiona Intro. Sepáralos con ;",
  ["no item with this ID: "] = "ningún objeto con este ID: ",
  ["Double confirmation: also ask me to type \"%s\""] = "Doble confirmación: pedirme también escribir \"%s\"",
  ["Click: open the list. Drag: move this button."] = "Clic: abrir la lista. Arrastrar: mover este botón.",
}

ns.L = setmetatable(GetLocale():match("^es") and es or {}, { __index = function(_, text) return text end })
