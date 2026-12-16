#!/usr/bin/env swift
// Writes Resources/<lang>.lproj/Localizable.strings for every language Prism ships.
//
// Fails (exit 1) if any UI string used in Sources/Prism has no translation, or if a translation's format
// specifiers (%@, %d, %%) don't match the English key. build.sh runs this: `swift Tools/gen_locales.swift`.
import Foundation

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let langs = ["es", "pt-BR", "fr", "de", "ru", "it"]

// key: [es, pt-BR, fr, de, ru, it]
let table: [String: [String]] = [
    #" + macro keys"#: [#" + teclas macro"#, #" + teclas macro"#, #" + touches macro"#, #" + Makrotasten"#, #" + макроклавиши"#, #" + tasti macro"#],
    #"%@ copy"#: [#"%@ copia"#, #"%@ cópia"#, #"%@ copie"#, #"%@ Kopie"#, #"%@ копия"#, #"%@ copia"#],
    #"%@ is controlling your Razer devices and overrides Prism's lighting."#: [#"%@ está controlando tus dispositivos Razer y anula la iluminación de Prism."#, #"%@ está controlando seus dispositivos Razer e sobrescreve a iluminação do Prism."#, #"%@ contrôle vos périphériques Razer et remplace l'éclairage de Prism."#, #"%@ steuert deine Razer-Geräte und überschreibt die Beleuchtung von Prism."#, #"%@ управляет вашими устройствами Razer и перезаписывает подсветку Prism."#, #"%@ sta controllando i tuoi dispositivi Razer e sovrascrive l'illuminazione di Prism."#],
    #"%d%% charging"#: [#"%d%% cargando"#, #"%d%% carregando"#, #"%d%% en charge"#, #"%d%% lädt"#, #"%d%% заряжается"#, #"%d%% in carica"#],
    #"15 fps (lowest CPU)"#: [#"15 fps (mínimo uso de CPU)"#, #"15 fps (menor uso de CPU)"#, #"15 i/s (CPU minimale)"#, #"15 fps (geringste CPU-Last)"#, #"15 кадр/с (минимум CPU)"#, #"15 fps (CPU minima)"#],
    #"30 fps"#: [#"30 fps"#, #"30 fps"#, #"30 i/s"#, #"30 fps"#, #"30 кадр/с"#, #"30 fps"#],
    #"60 fps"#: [#"60 fps"#, #"60 fps"#, #"60 i/s"#, #"60 fps"#, #"60 кадр/с"#, #"60 fps"#],
    #"About"#: [#"Acerca de"#, #"Sobre"#, #"À propos"#, #"Über"#, #"О программе"#, #"Informazioni"#],
    #"Language"#: [#"Idioma"#, #"Idioma"#, #"Langue"#, #"Sprache"#, #"Язык"#, #"Lingua"#],
    #"Relaunch Now"#: [#"Reiniciar ahora"#, #"Reabrir agora"#, #"Relancer maintenant"#, #"Jetzt neu starten"#, #"Перезапустить"#, #"Riavvia ora"#],
    #"Relaunch Prism to apply the language."#: [#"Reinicia Prism para aplicar el idioma."#, #"Reabra o Prism para aplicar o idioma."#, #"Relancez Prism pour appliquer la langue."#, #"Starte Prism neu, um die Sprache zu übernehmen."#, #"Перезапустите Prism, чтобы применить язык."#, #"Riavvia Prism per applicare la lingua."#],
    #"Settings"#: [#"Ajustes"#, #"Ajustes"#, #"Réglages"#, #"Einstellungen"#, #"Настройки"#, #"Impostazioni"#],
    #"Settings…"#: [#"Ajustes…"#, #"Ajustes…"#, #"Réglages…"#, #"Einstellungen…"#, #"Настройки…"#, #"Impostazioni…"#],
    #"System default"#: [#"Igual que el sistema"#, #"Igual ao sistema"#, #"Comme le système"#, #"Wie System"#, #"Как в системе"#, #"Come il sistema"#],
    #"Accessory"#: [#"Accesorio"#, #"Acessório"#, #"Accessoire"#, #"Zubehör"#, #"Аксессуар"#, #"Accessorio"#],
    #"Add"#: [#"Sumar"#, #"Adição"#, #"Addition"#, #"Addieren"#, #"Сложение"#, #"Somma"#],
    #"Add Layer"#: [#"Añadir capa"#, #"Adicionar camada"#, #"Ajouter un calque"#, #"Ebene hinzufügen"#, #"Добавить слой"#, #"Aggiungi livello"#],
    #"All"#: [#"Todas"#, #"Todas"#, #"Toutes"#, #"Alle"#, #"Все"#, #"Tutti"#],
    #"Allow Input Monitoring for key effects"#: [#"Permitir Monitorización de entrada para efectos de teclas"#, #"Permitir Monitoramento de Entrada para efeitos de teclas"#, #"Autoriser la Surveillance de l'entrée pour les effets de touches"#, #"Eingabeüberwachung für Tasteneffekte erlauben"#, #"Разрешить Мониторинг ввода для эффектов клавиш"#, #"Consenti Monitoraggio input per gli effetti dei tasti"#],
    #"Angle"#: [#"Ángulo"#, #"Ângulo"#, #"Angle"#, #"Winkel"#, #"Угол"#, #"Angolo"#],
    #"Blend"#: [#"Fusión"#, #"Mesclagem"#, #"Fusion"#, #"Mischmodus"#, #"Наложение"#, #"Fusione"#],
    #"Breathing"#: [#"Respiración"#, #"Respiração"#, #"Respiration"#, #"Atmen"#, #"Дыхание"#, #"Respirazione"#],
    #"Brightness"#: [#"Brillo"#, #"Brilho"#, #"Luminosité"#, #"Helligkeit"#, #"Яркость"#, #"Luminosità"#],
    #"Brush"#: [#"Pincel"#, #"Pincel"#, #"Pinceau"#, #"Pinsel"#, #"Кисть"#, #"Pennello"#],
    #"Calm Breathing"#: [#"Respiración tranquila"#, #"Respiração calma"#, #"Respiration calme"#, #"Ruhiges Atmen"#, #"Спокойное дыхание"#, #"Respiro calmo"#],
    #"Choose Keys"#: [#"Elegir teclas"#, #"Escolher teclas"#, #"Choisir les touches"#, #"Tasten wählen"#, #"Выбрать клавиши"#, #"Scegli tasti"#],
    #"Clear"#: [#"Borrar"#, #"Limpar"#, #"Effacer"#, #"Leeren"#, #"Очистить"#, #"Cancella"#],
    #"Click keys to trigger reactive and ripple layers"#: [#"Haz clic en las teclas para activar las capas reactivas y de ondulación"#, #"Clique nas teclas para acionar as camadas reativas e de ondulação"#, #"Cliquez sur les touches pour déclencher les calques réactifs et d'ondulation"#, #"Klicke auf Tasten, um reaktive und Kräusel-Ebenen auszulösen"#, #"Нажимайте клавиши, чтобы запустить реактивные слои и волны"#, #"Fai clic sui tasti per attivare i livelli reattivi e a increspatura"#],
    #"Colour"#: [#"Color"#, #"Cor"#, #"Couleur"#, #"Farbe"#, #"Цвет"#, #"Colore"#],
    #"Colour 1"#: [#"Color 1"#, #"Cor 1"#, #"Couleur 1"#, #"Farbe 1"#, #"Цвет 1"#, #"Colore 1"#],
    #"Colour 2"#: [#"Color 2"#, #"Cor 2"#, #"Couleur 2"#, #"Farbe 2"#, #"Цвет 2"#, #"Colore 2"#],
    #"Colours"#: [#"Colores"#, #"Cores"#, #"Couleurs"#, #"Farben"#, #"Цвета"#, #"Colori"#],
    #"REAL-NATURAL (firmware)"#: [#"NATURAL DE VERDAD (firmware)"#, #"NATURAL DE VERDADE (firmware)"#, #"VRAIMENT NATUREL (firmware)"#, #"ECHT NATÜRLICH (Firmware)"#, #"ПО-НАСТОЯЩЕМУ ЕСТЕСТВЕННО (прошивка)"#, #"DAVVERO NATURALE (firmware)"#],
    #"REAL-NATURAL (software)"#: [#"NATURAL DE VERDAD (software)"#, #"NATURAL DE VERDADE (software)"#, #"VRAIMENT NATUREL (logiciel)"#, #"ECHT NATÜRLICH (Software)"#, #"ПО-НАСТОЯЩЕМУ ЕСТЕСТВЕННО (программно)"#, #"DAVVERO NATURALE (software)"#],
    #"Apple's default: wheel down moves the page up."#: [#"Predeterminado de Apple: la rueda hacia abajo sube la página."#, #"Padrão da Apple: rolar para baixo move a página para cima."#, #"Réglage d'Apple : molette vers le bas, la page monte."#, #"Apple-Standard: Rad nach unten bewegt die Seite nach oben."#, #"По умолчанию у Apple: колёсико вниз двигает страницу вверх."#, #"Predefinito di Apple: rotella giù sposta la pagina su."#],
    #"ANTI-HUMAN (macOS)"#: [#"ANTIHUMANO (macOS)"#, #"ANTI-HUMANO (macOS)"#, #"ANTI-HUMAIN (macOS)"#, #"MENSCHENFEINDLICH (macOS)"#, #"АНТИЧЕЛОВЕЧНО (macOS)"#, #"ANTIUMANO (macOS)"#],
    #"Prism corrects this mouse's wheel while it runs. Needs Accessibility access."#: [#"Prism corrige la rueda de este ratón mientras está abierto. Requiere acceso de Accesibilidad."#, #"O Prism corrige a roda deste mouse enquanto está aberto. Requer acesso de Acessibilidade."#, #"Prism corrige la molette de cette souris tant qu'il est ouvert. Nécessite l'accès Accessibilité."#, #"Prism korrigiert das Rad dieser Maus, solange es läuft. Benötigt Zugriff auf Bedienungshilfen."#, #"Prism исправляет колёсико этой мыши, пока запущен. Требуется Универсальный доступ."#, #"Prism corregge la rotella di questo mouse finché è aperto. Richiede l'accesso ad Accessibilità."#],
    #"0 overhead: stored in the mouse's firmware. Works without Prism and on any computer you plug it into. Pick another option to restore the factory setting."#: [#"0 de sobrecarga: guardado en el firmware del ratón. Funciona sin Prism y en cualquier ordenador al que lo conectes. Elige otra opción para restaurar el ajuste de fábrica."#, #"0 de sobrecarga: gravado no firmware do mouse. Funciona sem o Prism e em qualquer computador em que você o conectar. Escolha outra opção para restaurar o padrão de fábrica."#, #"0 surcoût : enregistré dans le firmware de la souris. Fonctionne sans Prism et sur tout ordinateur où vous la branchez. Choisissez une autre option pour revenir au réglage d'usine."#, #"0 Overhead: in der Firmware der Maus gespeichert. Funktioniert ohne Prism und an jedem Computer, an den du sie anschließt. Wähle eine andere Option, um die Werkseinstellung wiederherzustellen."#, #"0 накладных расходов: сохранено в прошивке мыши. Работает без Prism и на любом компьютере, к которому её подключить. Выберите другой вариант, чтобы вернуть заводскую настройку."#, #"0 overhead: salvato nel firmware del mouse. Funziona senza Prism e su qualsiasi computer a cui lo colleghi. Scegli un'altra opzione per ripristinare l'impostazione di fabbrica."#],
    #"The mouse didn't accept the change. Prism corrects it in software meanwhile."#: [#"El ratón no aceptó el cambio. Mientras tanto, Prism lo corrige por software."#, #"O mouse não aceitou a alteração. Enquanto isso, o Prism corrige por software."#, #"La souris n'a pas accepté la modification. En attendant, Prism la corrige par logiciel."#, #"Die Maus hat die Änderung nicht übernommen. Bis dahin korrigiert Prism sie per Software."#, #"Мышь не приняла изменение. Пока что Prism исправляет её программно."#, #"Il mouse non ha accettato la modifica. Nel frattempo Prism la corregge via software."#],
    #"The mouse has a custom wheel mapping. Choosing "firmware" replaces it."#: [#"El ratón tiene una asignación de rueda personalizada. Elegir «firmware» la reemplaza."#, #"O mouse tem um mapeamento de roda personalizado. Escolher “firmware” o substitui."#, #"La souris a une affectation de molette personnalisée. Choisir « firmware » la remplace."#, #"Die Maus hat eine eigene Radbelegung. „Firmware“ ersetzt sie."#, #"У мыши своя раскладка колёсика. Вариант «прошивка» её заменит."#, #"Il mouse ha una mappatura personalizzata della rotella. Scegliere «firmware» la sostituisce."#],
    #"This mouse has no onboard memory, so only Prism can correct it."#: [#"Este ratón no tiene memoria integrada, así que solo Prism puede corregirlo."#, #"Este mouse não tem memória interna, então só o Prism pode corrigi-lo."#, #"Cette souris n'a pas de mémoire intégrée : seul Prism peut la corriger."#, #"Diese Maus hat keinen internen Speicher, daher kann nur Prism sie korrigieren."#, #"У этой мыши нет встроенной памяти, поэтому исправить её может только Prism."#, #"Questo mouse non ha memoria integrata, quindi solo Prism può correggerlo."#],
    #"The mouse isn't answering. Move it to wake it; Prism checks again shortly."#: [#"El ratón no responde. Muévelo para despertarlo; Prism volverá a comprobarlo enseguida."#, #"O mouse não está respondendo. Mexa nele para despertá-lo; o Prism verifica de novo em instantes."#, #"La souris ne répond pas. Bougez-la pour la réveiller ; Prism vérifiera de nouveau sous peu."#, #"Die Maus antwortet nicht. Bewege sie, um sie aufzuwecken; Prism prüft gleich noch einmal."#, #"Мышь не отвечает. Подвигайте её, чтобы разбудить; Prism скоро проверит снова."#, #"Il mouse non risponde. Muovilo per riattivarlo; Prism ricontrolla a breve."#],
    #"Scroll acceleration"#: [#"Aceleración del desplazamiento"#, #"Aceleração da rolagem"#, #"Accélération du défilement"#, #"Scrollbeschleunigung"#, #"Ускорение прокрутки"#, #"Accelerazione dello scorrimento"#],
    #"Lines per notch"#: [#"Líneas por paso"#, #"Linhas por passo"#, #"Lignes par cran"#, #"Zeilen pro Raste"#, #"Строк за щелчок"#, #"Righe per scatto"#],
    #"Every notch scrolls the same distance, however fast you turn the wheel. Works while Prism runs. Needs Accessibility access."#: [#"Cada paso de la rueda desplaza la misma distancia, por rápido que la gires. Funciona mientras Prism está abierto. Requiere acceso de Accesibilidad."#, #"Cada passo da roda rola a mesma distância, não importa a velocidade. Funciona enquanto o Prism está aberto. Requer acesso de Acessibilidade."#, #"Chaque cran fait défiler la même distance, quelle que soit la vitesse de la molette. Fonctionne tant que Prism est ouvert. Nécessite l'accès Accessibilité."#, #"Jede Raste scrollt gleich weit, egal wie schnell du das Rad drehst. Funktioniert, solange Prism läuft. Benötigt Zugriff auf Bedienungshilfen."#, #"Каждый щелчок колёсика прокручивает одинаково, как быстро его ни крути. Работает, пока запущен Prism. Требуется Универсальный доступ."#, #"Ogni scatto scorre della stessa distanza, a qualsiasi velocità giri la rotella. Funziona finché Prism è aperto. Richiede l'accesso ad Accessibilità."#],
    #"macOS scrolls further the faster you turn the wheel."#: [#"macOS desplaza más cuanto más rápido giras la rueda."#, #"O macOS rola mais quanto mais rápido você gira a roda."#, #"macOS fait défiler plus loin quand vous tournez la molette plus vite."#, #"macOS scrollt weiter, je schneller du das Rad drehst."#, #"macOS прокручивает дальше, чем быстрее крутится колёсико."#, #"macOS scorre di più quanto più velocemente giri la rotella."#],
    #"Writing to the mouse…"#: [#"Escribiendo en el ratón…"#, #"Gravando no mouse…"#, #"Écriture dans la souris…"#, #"Wird in die Maus geschrieben…"#, #"Запись в мышь…"#, #"Scrittura nel mouse…"#],
    #"Credits"#: [#"Créditos"#, #"Créditos"#, #"Crédits"#, #"Danksagung"#, #"Благодарности"#, #"Riconoscimenti"#],
    #"Custom Paint"#: [#"Pintura personalizada"#, #"Pintura personalizada"#, #"Peinture personnalisée"#, #"Eigene Bemalung"#, #"Своя раскраска"#, #"Pittura personalizzata"#],
    #"Delete"#: [#"Eliminar"#, #"Apagar"#, #"Supprimer"#, #"Löschen"#, #"Удалить"#, #"Elimina"#],
    #"Density"#: [#"Densidad"#, #"Densidade"#, #"Densité"#, #"Dichte"#, #"Плотность"#, #"Densità"#],
    #"Device disconnected"#: [#"Dispositivo desconectado"#, #"Dispositivo desconectado"#, #"Périphérique déconnecté"#, #"Gerät getrennt"#, #"Устройство отключено"#, #"Dispositivo scollegato"#],
    #"Direction"#: [#"Dirección"#, #"Direção"#, #"Direction"#, #"Richtung"#, #"Направление"#, #"Direzione"#],
    #"Done"#: [#"Listo"#, #"Concluído"#, #"Terminé"#, #"Fertig"#, #"Готово"#, #"Fine"#],
    #"Devices"#: [#"Dispositivos"#, #"Dispositivos"#, #"Périphériques"#, #"Geräte"#, #"Устройства"#, #"Dispositivi"#],
    #"DPI"#: [#"DPI"#, #"DPI"#, #"DPI"#, #"DPI"#, #"DPI"#, #"DPI"#],
    #"Drag to choose which keys the selected layer lights"#: [#"Arrastra para elegir qué teclas ilumina la capa seleccionada"#, #"Arraste para escolher quais teclas a camada selecionada ilumina"#, #"Faites glisser pour choisir les touches éclairées par le calque sélectionné"#, #"Ziehen, um die Tasten der ausgewählten Ebene zu wählen"#, #"Проведите, чтобы выбрать клавиши, которые подсвечивает выбранный слой"#, #"Trascina per scegliere i tasti illuminati dal livello selezionato"#],
    #"Drag to paint the selected Custom Paint layer"#: [#"Arrastra para pintar la capa de pintura personalizada seleccionada"#, #"Arraste para pintar a camada de pintura personalizada selecionada"#, #"Faites glisser pour peindre le calque de peinture personnalisée sélectionné"#, #"Ziehen, um die ausgewählte Bemalungsebene zu bemalen"#, #"Проведите, чтобы раскрасить выбранный слой раскраски"#, #"Trascina per dipingere il livello di pittura personalizzata selezionato"#],
    #"Duplicate"#: [#"Duplicar"#, #"Duplicar"#, #"Dupliquer"#, #"Duplizieren"#, #"Дублировать"#, #"Duplica"#],
    #"Effect"#: [#"Efecto"#, #"Efeito"#, #"Effet"#, #"Effekt"#, #"Эффект"#, #"Effetto"#],
    #"Effect deleted"#: [#"Efecto eliminado"#, #"Efeito apagado"#, #"Effet supprimé"#, #"Effekt gelöscht"#, #"Эффект удалён"#, #"Effetto eliminato"#],
    #"Each mouse is set on its own. New mice start as REAL-NATURAL (software). Trackpads are never touched."#: [#"Cada ratón se configura por separado. Los ratones nuevos empiezan en NATURAL DE VERDAD (software). Los trackpads nunca se tocan."#, #"Cada mouse é configurado separadamente. Mouses novos começam em NATURAL DE VERDADE (software). Os trackpads nunca são alterados."#, #"Chaque souris se règle séparément. Les nouvelles souris démarrent en VRAIMENT NATUREL (logiciel). Les trackpads ne sont jamais modifiés."#, #"Jede Maus wird einzeln eingestellt. Neue Mäuse starten mit ECHT NATÜRLICH (Software). Trackpads werden nie verändert."#, #"Каждая мышь настраивается отдельно. Новые мыши начинают с ПО-НАСТОЯЩЕМУ ЕСТЕСТВЕННО (программно). Трекпады никогда не меняются."#, #"Ogni mouse si imposta a parte. I nuovi mouse partono da DAVVERO NATURALE (software). I trackpad non vengono mai toccati."#],
    #"No mouse connected"#: [#"Ningún ratón conectado"#, #"Nenhum mouse conectado"#, #"Aucune souris connectée"#, #"Keine Maus verbunden"#, #"Мышь не подключена"#, #"Nessun mouse collegato"#],
    #"Active"#: [#"Activo"#, #"Ativo"#, #"Actif"#, #"Aktiv"#, #"Активен"#, #"Attivo"#],
    #"Studio effect"#: [#"Efecto de Studio"#, #"Efeito do Studio"#, #"Effet Studio"#, #"Studio-Effekt"#, #"Эффект Studio"#, #"Effetto Studio"#],
    #"Open Prism"#: [#"Abrir Prism"#, #"Abrir Prism"#, #"Ouvrir Prism"#, #"Prism öffnen"#, #"Открыть Prism"#, #"Apri Prism"#],
    #"Pick a device or an effect"#: [#"Elige un dispositivo o un efecto"#, #"Escolha um dispositivo ou um efeito"#, #"Choisissez un appareil ou un effet"#, #"Wähle ein Gerät oder einen Effekt"#, #"Выберите устройство или эффект"#, #"Scegli un dispositivo o un effetto"#],
    #"Studio"#: [#"Studio"#, #"Studio"#, #"Studio"#, #"Studio"#, #"Studio"#, #"Studio"#],
    #"Shown on: %@"#: [#"Se muestra en: %@"#, #"Exibido em: %@"#, #"Affiché sur : %@"#, #"Angezeigt auf: %@"#, #"Показывается на: %@"#, #"Mostrato su: %@"#],
    #"No device uses Studio effects. Switch one on below."#: [#"Ningún dispositivo usa efectos de Studio. Activa uno abajo."#, #"Nenhum dispositivo usa efeitos do Studio. Ative um abaixo."#, #"Aucun appareil n'utilise les effets Studio. Activez-en un ci-dessous."#, #"Kein Gerät nutzt Studio-Effekte. Schalte unten eines ein."#, #"Ни одно устройство не использует эффекты Studio. Включите ниже."#, #"Nessun dispositivo usa gli effetti Studio. Attivane uno qui sotto."#],
    #"Uses its on-device effect"#: [#"Usa su efecto en el dispositivo"#, #"Usa o efeito do próprio dispositivo"#, #"Utilise son effet intégré"#, #"Nutzt seinen Geräteeffekt"#, #"Использует эффект устройства"#, #"Usa il suo effetto sul dispositivo"#],
    #"Privacy"#: [#"Privacidad"#, #"Privacidade"#, #"Confidentialité"#, #"Datenschutz"#, #"Конфиденциальность"#, #"Privacy"#],
    #"Logo light"#: [#"Luz del logo"#, #"Luz do logo"#, #"Éclairage du logo"#, #"Logo-Licht"#, #"Подсветка логотипа"#, #"Luce del logo"#],
    #"No colour lighting, not on the canvas: %@"#: [#"Sin iluminación de color, no está en el lienzo: %@"#, #"Sem iluminação colorida, fora da tela: %@"#, #"Sans éclairage couleur, absent du canevas : %@"#, #"Keine Farbbeleuchtung, nicht auf der Fläche: %@"#, #"Нет цветной подсветки, не на холсте: %@"#, #"Senza illuminazione a colori, non sulla tela: %@"#],
    #"Reset layout"#: [#"Restablecer disposición"#, #"Redefinir disposição"#, #"Réinitialiser la disposition"#, #"Anordnung zurücksetzen"#, #"Сбросить расположение"#, #"Ripristina disposizione"#],
    #"Single-colour logo LED: it can only be switched on or off."#: [#"LED del logo de un solo color: solo se puede encender o apagar."#, #"LED do logo de uma só cor: só pode ser ligado ou desligado."#, #"LED du logo monochrome : il ne peut qu'être allumé ou éteint."#, #"Einfarbige Logo-LED: Sie lässt sich nur ein- oder ausschalten."#, #"Одноцветный светодиод логотипа: его можно только включить или выключить."#, #"LED del logo a colore singolo: si può solo accendere o spegnere."#],
    #"This mouse has no lighting."#: [#"Este ratón no tiene iluminación."#, #"Este mouse não tem iluminação."#, #"Cette souris n'a pas d'éclairage."#, #"Diese Maus hat keine Beleuchtung."#, #"У этой мыши нет подсветки."#, #"Questo mouse non ha illuminazione."#],
    #"Arrange"#: [#"Organizar"#, #"Organizar"#, #"Disposer"#, #"Anordnen"#, #"Расположение"#, #"Disponi"#],
    #"View"#: [#"Vista"#, #"Visualização"#, #"Affichage"#, #"Ansicht"#, #"Вид"#, #"Vista"#],
    #"Aurora"#: [#"Aurora"#, #"Aurora"#, #"Aurore"#, #"Polarlicht"#, #"Сияние"#, #"Aurora"#],
    #"Candy"#: [#"Caramelo"#, #"Doce"#, #"Bonbon"#, #"Bonbon"#, #"Конфеты"#, #"Caramella"#],
    #"Custom"#: [#"Personalizado"#, #"Personalizado"#, #"Personnalisé"#, #"Eigene"#, #"Свои"#, #"Personalizzato"#],
    #"Forest"#: [#"Bosque"#, #"Floresta"#, #"Forêt"#, #"Wald"#, #"Лес"#, #"Foresta"#],
    #"Ice"#: [#"Hielo"#, #"Gelo"#, #"Glace"#, #"Eis"#, #"Лёд"#, #"Ghiaccio"#],
    #"Jungle"#: [#"Selva"#, #"Selva"#, #"Jungle"#, #"Dschungel"#, #"Джунгли"#, #"Giungla"#],
    #"Lava"#: [#"Lava"#, #"Lava"#, #"Lave"#, #"Lava"#, #"Лава"#, #"Lava"#],
    #"Neon"#: [#"Neón"#, #"Neon"#, #"Néon"#, #"Neon"#, #"Неон"#, #"Neon"#],
    #"Ocean"#: [#"Océano"#, #"Oceano"#, #"Océan"#, #"Ozean"#, #"Океан"#, #"Oceano"#],
    #"Sunset"#: [#"Atardecer"#, #"Pôr do sol"#, #"Coucher de soleil"#, #"Sonnenuntergang"#, #"Закат"#, #"Tramonto"#],
    #"Cancel"#: [#"Cancelar"#, #"Cancelar"#, #"Annuler"#, #"Abbrechen"#, #"Отмена"#, #"Annulla"#],
    #"Centre: %@"#: [#"Centro: %@"#, #"Centro: %@"#, #"Centre : %@"#, #"Mitte: %@"#, #"Центр: %@"#, #"Centro: %@"#],
    #"Centre: middle of the canvas"#: [#"Centro: medio del lienzo"#, #"Centro: meio da tela"#, #"Centre : milieu du canevas"#, #"Mitte: Mitte der Fläche"#, #"Центр: середина холста"#, #"Centro: centro della tela"#],
    #"Click anywhere on the canvas to put the wheel's centre there"#: [#"Haz clic en cualquier punto del lienzo para poner ahí el centro de la rueda"#, #"Clique em qualquer ponto da tela para pôr ali o centro da roda"#, #"Cliquez n'importe où sur le canevas pour y placer le centre de la roue"#, #"Klicke irgendwo auf die Fläche, um die Radmitte dorthin zu setzen"#, #"Нажмите в любом месте холста, чтобы поставить туда центр колеса"#, #"Fai clic in qualsiasi punto della tela per metterci il centro della ruota"#],
    #"point on the canvas"#: [#"punto del lienzo"#, #"ponto da tela"#, #"point du canevas"#, #"Punkt auf der Fläche"#, #"точка на холсте"#, #"punto della tela"#],
    #"Clockwise"#: [#"En sentido horario"#, #"Sentido horário"#, #"Sens horaire"#, #"Im Uhrzeigersinn"#, #"По часовой"#, #"Orario"#],
    #"Counter-clockwise"#: [#"Antihorario"#, #"Anti-horário"#, #"Sens antihoraire"#, #"Gegen den Uhrzeigersinn"#, #"Против часовой"#, #"Antiorario"#],
    #"Pick centre"#: [#"Elegir centro"#, #"Escolher centro"#, #"Choisir le centre"#, #"Mitte wählen"#, #"Выбрать центр"#, #"Scegli centro"#],
    #"Reset"#: [#"Restablecer"#, #"Redefinir"#, #"Réinitialiser"#, #"Zurücksetzen"#, #"Сбросить"#, #"Ripristina"#],
    #"eGPU"#: [#"eGPU"#, #"eGPU"#, #"eGPU"#, #"eGPU"#, #"eGPU"#, #"eGPU"#],
    #"Eraser"#: [#"Borrador"#, #"Borracha"#, #"Gomme"#, #"Radierer"#, #"Ластик"#, #"Gomma"#],
    #"Fire"#: [#"Fuego"#, #"Fogo"#, #"Feu"#, #"Feuer"#, #"Огонь"#, #"Fuoco"#],
    #"Frame rate"#: [#"Fotogramas por segundo"#, #"Taxa de quadros"#, #"Fréquence d'images"#, #"Bildrate"#, #"Частота кадров"#, #"Frequenza fotogrammi"#],
    #"General"#: [#"General"#, #"Geral"#, #"Général"#, #"Allgemein"#, #"Основные"#, #"Generali"#],
    #"Gradient"#: [#"Degradado"#, #"Gradiente"#, #"Dégradé"#, #"Verlauf"#, #"Градиент"#, #"Sfumatura"#],
    #"Headset"#: [#"Auriculares"#, #"Headset"#, #"Casque"#, #"Headset"#, #"Гарнитура"#, #"Cuffie"#],
    #"Inferno"#: [#"Infierno"#, #"Inferno"#, #"Enfer"#, #"Inferno"#, #"Инферно"#, #"Inferno"#],
    #"Keyboard"#: [#"Teclado"#, #"Teclado"#, #"Clavier"#, #"Tastatur"#, #"Клавиатура"#, #"Tastiera"#],
    #"Keyboard %d×%d"#: [#"Teclado %d×%d"#, #"Teclado %d×%d"#, #"Clavier %d×%d"#, #"Tastatur %d×%d"#, #"Клавиатура %d×%d"#, #"Tastiera %d×%d"#],
    #"Keyboard (full size)"#: [#"Teclado (completo)"#, #"Teclado (tamanho completo)"#, #"Clavier (complet)"#, #"Tastatur (volle Größe)"#, #"Клавиатура (полноразмерная)"#, #"Tastiera (completa)"#],
    #"Keyboard (tenkeyless)"#: [#"Teclado (TKL)"#, #"Teclado (TKL)"#, #"Clavier (TKL)"#, #"Tastatur (TKL)"#, #"Клавиатура (TKL)"#, #"Tastiera (TKL)"#],
    #"keys"#: [#"teclas"#, #"teclas"#, #"touches"#, #"Tasten"#, #"клавиши"#, #"tasti"#],
    #"Launch at login"#: [#"Abrir al iniciar sesión"#, #"Abrir ao iniciar sessão"#, #"Ouvrir à la connexion"#, #"Beim Anmelden öffnen"#, #"Открывать при входе"#, #"Apri al login"#],
    #"Layers"#: [#"Capas"#, #"Camadas"#, #"Calques"#, #"Ebenen"#, #"Слои"#, #"Livelli"#],
    #"Left"#: [#"Izquierda"#, #"Esquerda"#, #"Gauche"#, #"Links"#, #"Слева"#, #"Sinistra"#],
    #"Lighten"#: [#"Aclarar"#, #"Clarear"#, #"Éclaircir"#, #"Aufhellen"#, #"Замена светлым"#, #"Schiarisci"#],
    #"Lighting"#: [#"Iluminación"#, #"Iluminação"#, #"Éclairage"#, #"Beleuchtung"#, #"Подсветка"#, #"Illuminazione"#],
    #"Lights: %d selected keys"#: [#"Ilumina: %d teclas seleccionadas"#, #"Ilumina: %d teclas selecionadas"#, #"Éclaire : %d touches sélectionnées"#, #"Leuchtet: %d ausgewählte Tasten"#, #"Подсвечивает: выбрано клавиш — %d"#, #"Illumina: %d tasti selezionati"#],
    #"Lights: whole device"#: [#"Ilumina: todo el dispositivo"#, #"Ilumina: o dispositivo inteiro"#, #"Éclaire : tout le périphérique"#, #"Leuchtet: ganzes Gerät"#, #"Подсвечивает: всё устройство"#, #"Illumina: tutto il dispositivo"#],
    #"Limited to selected keys"#: [#"Limitada a las teclas seleccionadas"#, #"Limitada às teclas selecionadas"#, #"Limité aux touches sélectionnées"#, #"Auf ausgewählte Tasten beschränkt"#, #"Только выбранные клавиши"#, #"Limitato ai tasti selezionati"#],
    #"Logo"#: [#"Logo"#, #"Logo"#, #"Logo"#, #"Logo"#, #"Логотип"#, #"Logo"#],
    #"Mouse"#: [#"Ratón"#, #"Mouse"#, #"Souris"#, #"Maus"#, #"Мышь"#, #"Mouse"#],
    #"Mouse dock"#: [#"Base para ratón"#, #"Base para mouse"#, #"Station pour souris"#, #"Maus-Dock"#, #"Док-станция мыши"#, #"Base per mouse"#],
    #"Mouse mat"#: [#"Alfombrilla"#, #"Mousepad"#, #"Tapis de souris"#, #"Mauspad"#, #"Коврик для мыши"#, #"Tappetino"#],
    #"Multiply"#: [#"Multiplicar"#, #"Multiplicação"#, #"Produit"#, #"Multiplizieren"#, #"Умножение"#, #"Moltiplica"#],
    #"Name"#: [#"Nombre"#, #"Nome"#, #"Nom"#, #"Name"#, #"Название"#, #"Nome"#],
    #"New Effect"#: [#"Nuevo efecto"#, #"Novo efeito"#, #"Nouvel effet"#, #"Neuer Effekt"#, #"Новый эффект"#, #"Nuovo effetto"#],
    #"Night Sky"#: [#"Cielo nocturno"#, #"Céu noturno"#, #"Ciel nocturne"#, #"Nachthimmel"#, #"Ночное небо"#, #"Cielo notturno"#],
    #"none"#: [#"ninguno"#, #"nenhum"#, #"aucun"#, #"keiner"#, #"нет"#, #"nessuno"#],
    #"None connected"#: [#"Ninguno conectado"#, #"Nenhum conectado"#, #"Aucun connecté"#, #"Keine verbunden"#, #"Нет подключённых"#, #"Nessuno collegato"#],
    #"Normal"#: [#"Normal"#, #"Normal"#, #"Normal"#, #"Normal"#, #"Обычный"#, #"Normale"#],
    #"Ocean Ripple"#: [#"Ondas del océano"#, #"Ondas do oceano"#, #"Ondes océaniques"#, #"Ozeanwellen"#, #"Океанская рябь"#, #"Onde dell'oceano"#],
    #"Off"#: [#"Apagado"#, #"Desligado"#, #"Désactivé"#, #"Aus"#, #"Выкл."#, #"Spento"#],
    #"On-device effect"#: [#"Efecto en el dispositivo"#, #"Efeito no dispositivo"#, #"Effet intégré"#, #"Effekt auf dem Gerät"#, #"Эффект устройства"#, #"Effetto sul dispositivo"#],
    #"One"#: [#"Uno"#, #"Uma"#, #"Une"#, #"Eine"#, #"Один"#, #"Uno"#],
    #"Opacity"#: [#"Opacidad"#, #"Opacidade"#, #"Opacité"#, #"Deckkraft"#, #"Непрозрачность"#, #"Opacità"#],
    #"Open Accessibility Settings"#: [#"Abrir ajustes de Accesibilidad"#, #"Abrir Ajustes de Acessibilidade"#, #"Ouvrir les réglages d'Accessibilité"#, #"Bedienungshilfen-Einstellungen öffnen"#, #"Открыть настройки Универсального доступа"#, #"Apri impostazioni Accessibilità"#],
    #"Paint"#: [#"Pintar"#, #"Pintar"#, #"Peindre"#, #"Malen"#, #"Рисовать"#, #"Dipingi"#],
    #"Prism"#: [#"Prism"#, #"Prism"#, #"Prism"#, #"Prism"#, #"Prism"#, #"Prism"#],
    #"Prism has no network code: no analytics, no crash reporting, no update checks. Settings are one JSON file on this Mac."#: [#"Prism no tiene código de red: sin analíticas, sin informes de fallos, sin buscar actualizaciones. Los ajustes son un archivo JSON en este Mac."#, #"O Prism não tem código de rede: sem análises, sem relatórios de falhas, sem verificação de atualizações. Os ajustes são um arquivo JSON neste Mac."#, #"Prism n'a aucun code réseau : pas d'analyses, pas de rapports de plantage, pas de recherche de mises à jour. Les réglages tiennent dans un fichier JSON sur ce Mac."#, #"Prism hat keinen Netzwerkcode: keine Analysen, keine Absturzberichte, keine Update-Prüfung. Die Einstellungen sind eine JSON-Datei auf diesem Mac."#, #"В Prism нет сетевого кода: ни аналитики, ни отчётов о сбоях, ни проверки обновлений. Настройки хранятся в одном JSON-файле на этом Mac."#, #"Prism non ha codice di rete: niente analisi, niente segnalazioni di arresti anomali, niente controllo aggiornamenti. Le impostazioni sono un file JSON su questo Mac."#],
    #"Quit"#: [#"Salir"#, #"Encerrar"#, #"Quitter"#, #"Beenden"#, #"Выйти"#, #"Esci"#],
    #"Quit %@"#: [#"Salir de %@"#, #"Encerrar %@"#, #"Quitter %@"#, #"%@ beenden"#, #"Завершить %@"#, #"Esci da %@"#],
    #"Rainbow"#: [#"Arcoíris"#, #"Arco-íris"#, #"Arc-en-ciel"#, #"Regenbogen"#, #"Радуга"#, #"Arcobaleno"#],
    #"Random"#: [#"Aleatorio"#, #"Aleatório"#, #"Aléatoire"#, #"Zufällig"#, #"Случайно"#, #"Casuale"#],
    #"Reactive"#: [#"Reactivo"#, #"Reativo"#, #"Réactif"#, #"Reaktiv"#, #"Реакция"#, #"Reattivo"#],
    #"Remove"#: [#"Quitar"#, #"Remover"#, #"Retirer"#, #"Entfernen"#, #"Убрать"#, #"Rimuovi"#],
    #"Right"#: [#"Derecha"#, #"Direita"#, #"Droite"#, #"Rechts"#, #"Справа"#, #"Destra"#],
    #"Ring width"#: [#"Grosor del anillo"#, #"Largura do anel"#, #"Largeur de l'anneau"#, #"Ringbreite"#, #"Ширина кольца"#, #"Larghezza anello"#],
    #"Ripple"#: [#"Ondulación"#, #"Ondulação"#, #"Ondulation"#, #"Kräuseln"#, #"Волна от нажатия"#, #"Increspatura"#],
    #"Runs on the device itself: zero CPU, keeps going after Prism quits."#: [#"Se ejecuta en el propio dispositivo: cero CPU, sigue funcionando al cerrar Prism."#, #"Roda no próprio dispositivo: zero CPU, continua após fechar o Prism."#, #"S'exécute sur le périphérique : aucune charge CPU, continue après la fermeture de Prism."#, #"Läuft auf dem Gerät selbst: null CPU-Last, läuft nach dem Beenden von Prism weiter."#, #"Работает на самом устройстве: ноль нагрузки на CPU, продолжает работать после выхода из Prism."#, #"Funziona sul dispositivo: zero CPU, continua anche dopo la chiusura di Prism."#],
    #"Save current DPI as a stage"#: [#"Guardar los DPI actuales como nivel"#, #"Salvar o DPI atual como estágio"#, #"Enregistrer le DPI actuel comme palier"#, #"Aktuelle DPI als Stufe speichern"#, #"Сохранить текущий DPI как ступень"#, #"Salva i DPI attuali come livello"#],
    #"Scale"#: [#"Escala"#, #"Escala"#, #"Échelle"#, #"Skalierung"#, #"Масштаб"#, #"Scala"#],
    #"Screen"#: [#"Trama"#, #"Tela"#, #"Superposition"#, #"Negativ multiplizieren"#, #"Экран"#, #"Scolora"#],
    #"Scroll wheel"#: [#"Rueda"#, #"Roda"#, #"Molette"#, #"Mausrad"#, #"Колёсико"#, #"Rotella"#],
    #"Scrolling"#: [#"Desplazamiento"#, #"Rolagem"#, #"Défilement"#, #"Scrollen"#, #"Прокрутка"#, #"Scorrimento"#],
    #"Select a layer to edit it."#: [#"Selecciona una capa para editarla."#, #"Selecione uma camada para editá-la."#, #"Sélectionnez un calque pour le modifier."#, #"Wähle eine Ebene zum Bearbeiten."#, #"Выберите слой, чтобы изменить его."#, #"Seleziona un livello per modificarlo."#],
    #"Select keys"#: [#"Elegir teclas"#, #"Selecionar teclas"#, #"Sélectionner"#, #"Tasten wählen"#, #"Выбор клавиш"#, #"Seleziona tasti"#],
    #"Sensitivity"#: [#"Sensibilidad"#, #"Sensibilidade"#, #"Sensibilité"#, #"Empfindlichkeit"#, #"Чувствительность"#, #"Sensibilità"#],
    #"Show layer"#: [#"Mostrar capa"#, #"Mostrar camada"#, #"Afficher le calque"#, #"Ebene anzeigen"#, #"Показать слой"#, #"Mostra livello"#],
    #"Show settings file"#: [#"Mostrar archivo de ajustes"#, #"Mostrar arquivo de ajustes"#, #"Afficher le fichier de réglages"#, #"Einstellungsdatei zeigen"#, #"Показать файл настроек"#, #"Mostra file impostazioni"#],
    #"Shows the active Studio effect (%@). Rendered by Prism, nothing is written to the device's memory."#: [#"Muestra el efecto de Studio activo (%@). Lo genera Prism; no se escribe nada en la memoria del dispositivo."#, #"Mostra o efeito do Studio ativo (%@). Gerado pelo Prism; nada é gravado na memória do dispositivo."#, #"Affiche l'effet Studio actif (%@). Rendu par Prism, rien n'est écrit dans la mémoire du périphérique."#, #"Zeigt den aktiven Studio-Effekt (%@). Von Prism berechnet, nichts wird in den Gerätespeicher geschrieben."#, #"Показывает активный эффект Studio (%@). Его рисует Prism, в память устройства ничего не записывается."#, #"Mostra l'effetto Studio attivo (%@). Generato da Prism, nulla viene scritto nella memoria del dispositivo."#],
    #"Single zone"#: [#"Zona única"#, #"Zona única"#, #"Zone unique"#, #"Einzelne Zone"#, #"Одна зона"#, #"Zona singola"#],
    #"Polling rate"#: [#"Frecuencia de sondeo"#, #"Taxa de sondagem"#, #"Taux d'interrogation"#, #"Abfragerate"#, #"Частота опроса"#, #"Frequenza di polling"#],
    #"Highest available"#: [#"La más alta disponible"#, #"A mais alta disponível"#, #"La plus élevée possible"#, #"Höchste verfügbare"#, #"Максимальная"#, #"La più alta disponibile"#],
    #"Set by the device"#: [#"Definida por el dispositivo"#, #"Definida pelo dispositivo"#, #"Définie par l'appareil"#, #"Vom Gerät festgelegt"#, #"Задаётся устройством"#, #"Impostata dal dispositivo"#],
    #"Deliberately not a setting. This model doesn't let Prism change its polling rate, so it runs at its own rate."#: [#"No es un ajuste a propósito. Este modelo no deja que Prism cambie su frecuencia de sondeo, así que funciona a la suya."#, #"Não é uma opção de propósito. Este modelo não deixa o Prism mudar a taxa de sondagem, então funciona na própria taxa."#, #"Volontairement non réglable. Ce modèle ne laisse pas Prism changer son taux d'interrogation : il fonctionne à son propre taux."#, #"Absichtlich keine Einstellung. Dieses Modell lässt Prism die Abfragerate nicht ändern, daher läuft es mit seiner eigenen."#, #"Намеренно не настраивается. Эта модель не позволяет Prism менять частоту опроса, поэтому работает на своей."#, #"Volutamente non regolabile. Questo modello non permette a Prism di cambiare la frequenza di polling, quindi usa la propria."#],
    #"Deliberately not a setting: Prism always runs the device at the highest polling rate it supports."#: [#"No es un ajuste a propósito: Prism siempre usa la frecuencia de sondeo más alta que admite el dispositivo."#, #"Não é uma opção de propósito: o Prism sempre usa a maior taxa de sondagem que o dispositivo suporta."#, #"Volontairement non réglable : Prism utilise toujours le taux d'interrogation le plus élevé que l'appareil prend en charge."#, #"Absichtlich keine Einstellung: Prism nutzt immer die höchste Abfragerate, die das Gerät unterstützt."#, #"Намеренно не настраивается: Prism всегда использует максимальную частоту опроса, которую поддерживает устройство."#, #"Volutamente non regolabile: Prism usa sempre la frequenza di polling più alta supportata dal dispositivo."#],
    #"Rename"#: [#"Cambiar nombre"#, #"Renomear"#, #"Renommer"#, #"Umbenennen"#, #"Переименовать"#, #"Rinomina"#],
    #"Source"#: [#"Origen"#, #"Origem"#, #"Source"#, #"Quelle"#, #"Источник"#, #"Sorgente"#],
    #"Spectrum"#: [#"Espectro"#, #"Espectro"#, #"Spectre"#, #"Spektrum"#, #"Спектр"#, #"Spettro"#],
    #"Spectrum Cycle"#: [#"Ciclo de espectro"#, #"Ciclo de espectro"#, #"Cycle spectral"#, #"Spektrumzyklus"#, #"Цикл спектра"#, #"Ciclo spettro"#],
    #"Spectrum Wave"#: [#"Onda espectral"#, #"Onda espectral"#, #"Vague spectrale"#, #"Spektrumwelle"#, #"Спектральная волна"#, #"Onda spettrale"#],
    #"Speed"#: [#"Velocidad"#, #"Velocidade"#, #"Vitesse"#, #"Geschwindigkeit"#, #"Скорость"#, #"Velocità"#],
    #"Spread"#: [#"Alcance"#, #"Alcance"#, #"Étendue"#, #"Ausbreitung"#, #"Охват"#, #"Estensione"#],
    #"Stages"#: [#"Niveles"#, #"Estágios"#, #"Paliers"#, #"Stufen"#, #"Ступени"#, #"Livelli DPI"#],
    #"Starlight"#: [#"Luz estelar"#, #"Luz estelar"#, #"Lumière stellaire"#, #"Sternenlicht"#, #"Звёздный свет"#, #"Luce stellare"#],
    #"Start painting"#: [#"Empezar a pintar"#, #"Começar a pintar"#, #"Commencer à peindre"#, #"Malen beginnen"#, #"Начать рисовать"#, #"Inizia a dipingere"#],
    #"Startup"#: [#"Inicio"#, #"Inicialização"#, #"Démarrage"#, #"Start"#, #"Запуск"#, #"Avvio"#],
    #"Static"#: [#"Estático"#, #"Estático"#, #"Statique"#, #"Statisch"#, #"Статичный"#, #"Statico"#],
    #"Static effects render once and then stop. Animated effects run one timer for all devices. Wireless devices update as fast as their receiver allows."#: [#"Los efectos estáticos se generan una vez y se detienen. Los animados usan un solo temporizador para todos los dispositivos. Los inalámbricos se actualizan tan rápido como lo permita su receptor."#, #"Efeitos estáticos são gerados uma vez e param. Efeitos animados usam um único temporizador para todos os dispositivos. Dispositivos sem fio atualizam tão rápido quanto o receptor permite."#, #"Les effets statiques sont rendus une fois puis s'arrêtent. Les effets animés utilisent une seule minuterie pour tous les périphériques. Les périphériques sans fil se mettent à jour aussi vite que leur récepteur le permet."#, #"Statische Effekte werden einmal berechnet und stoppen dann. Animierte Effekte nutzen einen Timer für alle Geräte. Kabellose Geräte aktualisieren so schnell, wie ihr Empfänger es zulässt."#, #"Статичные эффекты рисуются один раз и останавливаются. Анимированные используют один таймер на все устройства. Беспроводные устройства обновляются так быстро, как позволяет их приёмник."#, #"Gli effetti statici vengono generati una volta e poi si fermano. Quelli animati usano un solo timer per tutti i dispositivi. I dispositivi wireless si aggiornano alla velocità consentita dal ricevitore."#],
    #"Studio effects"#: [#"Efectos de Studio"#, #"Efeitos do Studio"#, #"Effets Studio"#, #"Studio-Effekte"#, #"Эффекты Studio"#, #"Effetti Studio"#],
    #"Test keys"#: [#"Probar teclas"#, #"Testar teclas"#, #"Tester"#, #"Tasten testen"#, #"Тест клавиш"#, #"Prova tasti"#],
    #"Tool"#: [#"Herramienta"#, #"Ferramenta"#, #"Outil"#, #"Werkzeug"#, #"Инструмент"#, #"Strumento"#],
    #"Two"#: [#"Dos"#, #"Duas"#, #"Deux"#, #"Zwei"#, #"Два"#, #"Due"#],
    #"USB protocol and device data: librazermacos / razer-macos (GPL-2.0), based on OpenRazer. Scroll reversal approach: Scroll Reverser by Nick Moore (Apache-2.0). Prism is distributed under GPL-2.0."#: [#"Protocolo USB y datos de dispositivos: librazermacos / razer-macos (GPL-2.0), basados en OpenRazer. Método de inversión del desplazamiento: Scroll Reverser de Nick Moore (Apache-2.0). Prism se distribuye bajo GPL-2.0."#, #"Protocolo USB e dados de dispositivos: librazermacos / razer-macos (GPL-2.0), baseados no OpenRazer. Método de inversão da rolagem: Scroll Reverser de Nick Moore (Apache-2.0). O Prism é distribuído sob a GPL-2.0."#, #"Protocole USB et données des périphériques : librazermacos / razer-macos (GPL-2.0), basés sur OpenRazer. Méthode d'inversion du défilement : Scroll Reverser de Nick Moore (Apache-2.0). Prism est distribué sous GPL-2.0."#, #"USB-Protokoll und Gerätedaten: librazermacos / razer-macos (GPL-2.0), basierend auf OpenRazer. Verfahren zur Scroll-Umkehr: Scroll Reverser von Nick Moore (Apache-2.0). Prism steht unter der GPL-2.0."#, #"USB-протокол и данные устройств: librazermacos / razer-macos (GPL-2.0) на основе OpenRazer. Способ инверсии прокрутки: Scroll Reverser от Nick Moore (Apache-2.0). Prism распространяется под GPL-2.0."#, #"Protocollo USB e dati dei dispositivi: librazermacos / razer-macos (GPL-2.0), basati su OpenRazer. Metodo di inversione dello scorrimento: Scroll Reverser di Nick Moore (Apache-2.0). Prism è distribuito sotto GPL-2.0."#],
    #"Use This Effect"#: [#"Usar este efecto"#, #"Usar este efeito"#, #"Utiliser cet effet"#, #"Diesen Effekt verwenden"#, #"Использовать этот эффект"#, #"Usa questo effetto"#],
    #"Wave"#: [#"Onda"#, #"Onda"#, #"Vague"#, #"Welle"#, #"Волна"#, #"Onda"#],
    #"Wavelength"#: [#"Longitud de onda"#, #"Comprimento de onda"#, #"Longueur d'onde"#, #"Wellenlänge"#, #"Длина волны"#, #"Lunghezza d'onda"#],
    #"Wheel"#: [#"Rueda de color"#, #"Roda de cores"#, #"Roue chromatique"#, #"Farbrad"#, #"Цветовое колесо"#, #"Ruota dei colori"#],
    #"Can't import this file"#: [#"No se puede importar este archivo"#, #"Não é possível importar este arquivo"#, #"Impossible d'importer ce fichier"#, #"Diese Datei kann nicht importiert werden"#, #"Не удаётся импортировать этот файл"#, #"Impossibile importare questo file"#],
    #"Import Synapse Effect…"#: [#"Importar efecto de Synapse…"#, #"Importar efeito do Synapse…"#, #"Importer un effet Synapse…"#, #"Synapse-Effekt importieren…"#, #"Импортировать эффект Synapse…"#, #"Importa effetto Synapse…"#],
    #"Lights: none"#: [#"Ilumina: nada"#, #"Ilumina: nada"#, #"Éclaire : rien"#, #"Leuchtet: nichts"#, #"Подсветка: нет"#, #"Illumina: niente"#],
    #"None of this effect's layers have an equivalent in Prism."#: [#"Ninguna capa de este efecto tiene equivalente en Prism."#, #"Nenhuma camada deste efeito tem equivalente no Prism."#, #"Aucun calque de cet effet n'a d'équivalent dans Prism."#, #"Keine Ebene dieses Effekts hat eine Entsprechung in Prism."#, #"Ни у одного слоя этого эффекта нет аналога в Prism."#, #"Nessun livello di questo effetto ha un equivalente in Prism."#],
    #"Nothing to import"#: [#"Nada que importar"#, #"Nada para importar"#, #"Rien à importer"#, #"Nichts zu importieren"#, #"Нечего импортировать"#, #"Niente da importare"#],
    #"Prism has no equivalent for these Synapse layers: %@."#: [#"Prism no tiene equivalente para estas capas de Synapse: %@."#, #"O Prism não tem equivalente para estas camadas do Synapse: %@."#, #"Prism n'a pas d'équivalent pour ces calques Synapse : %@."#, #"Prism hat keine Entsprechung für diese Synapse-Ebenen: %@."#, #"В Prism нет аналога для этих слоёв Synapse: %@."#, #"Prism non ha un equivalente per questi livelli di Synapse: %@."#],
    #"Prism imports Chroma Studio effects exported from Synapse 3 or Synapse 4 (.ChromaEffects files)."#: [#"Prism importa efectos de Chroma Studio exportados desde Synapse 3 o Synapse 4 (archivos .ChromaEffects)."#, #"O Prism importa efeitos do Chroma Studio exportados do Synapse 3 ou Synapse 4 (arquivos .ChromaEffects)."#, #"Prism importe les effets Chroma Studio exportés depuis Synapse 3 ou Synapse 4 (fichiers .ChromaEffects)."#, #"Prism importiert Chroma-Studio-Effekte, die aus Synapse 3 oder Synapse 4 exportiert wurden (.ChromaEffects-Dateien)."#, #"Prism импортирует эффекты Chroma Studio, экспортированные из Synapse 3 или Synapse 4 (файлы .ChromaEffects)."#, #"Prism importa gli effetti Chroma Studio esportati da Synapse 3 o Synapse 4 (file .ChromaEffects)."#],
    #"Some layers were left out"#: [#"Se omitieron algunas capas"#, #"Algumas camadas foram omitidas"#, #"Certains calques ont été ignorés"#, #"Einige Ebenen wurden ausgelassen"#, #"Некоторые слои пропущены"#, #"Alcuni livelli sono stati omessi"#],
    #"Added to the Studio"#: [#"Añadido al Studio"#, #"Adicionado ao Studio"#, #"Ajouté au Studio"#, #"Zum Studio hinzugefügt"#, #"Добавлено в Studio"#, #"Aggiunto allo Studio"#],
    #"Browse Chroma Gallery…"#: [#"Explorar Chroma Gallery…"#, #"Explorar a Chroma Gallery…"#, #"Parcourir Chroma Gallery…"#, #"Chroma Gallery durchsuchen…"#, #"Открыть Chroma Gallery…"#, #"Sfoglia Chroma Gallery…"#],
    #"Chroma Gallery"#: [#"Chroma Gallery"#, #"Chroma Gallery"#, #"Chroma Gallery"#, #"Chroma Gallery"#, #"Chroma Gallery"#, #"Chroma Gallery"#],
    #"Import"#: [#"Importar"#, #"Importar"#, #"Importer"#, #"Importieren"#, #"Импорт"#, #"Importa"#],
    #"Open in Studio"#: [#"Abrir en Studio"#, #"Abrir no Studio"#, #"Ouvrir dans Studio"#, #"Im Studio öffnen"#, #"Открыть в Studio"#, #"Apri nello Studio"#],
    #"The download isn't a Synapse effect Prism can read. Some profiles are shared in other formats."#: [#"La descarga no es un efecto de Synapse que Prism pueda leer. Algunos perfiles se comparten en otros formatos."#, #"O download não é um efeito do Synapse que o Prism consiga ler. Alguns perfis são compartilhados em outros formatos."#, #"Le téléchargement n'est pas un effet Synapse lisible par Prism. Certains profils sont partagés dans d'autres formats."#, #"Der Download ist kein Synapse-Effekt, den Prism lesen kann. Manche Profile werden in anderen Formaten geteilt."#, #"Загрузка не является эффектом Synapse, который может прочитать Prism. Некоторые профили распространяются в других форматах."#, #"Il download non è un effetto Synapse leggibile da Prism. Alcuni profili sono condivisi in altri formati."#],
    #"%d profiles"#: [#"%d perfiles"#, #"%d perfis"#, #"%d profils"#, #"%d Profile"#, #"Профилей: %d"#, #"%d profili"#],
    #"by %@"#: [#"de %@"#, #"por %@"#, #"par %@"#, #"von %@"#, #"автор: %@"#, #"di %@"#],
    #"Can't load the gallery"#: [#"No se puede cargar la galería"#, #"Não é possível carregar a galeria"#, #"Impossible de charger la galerie"#, #"Die Galerie kann nicht geladen werden"#, #"Не удаётся загрузить галерею"#, #"Impossibile caricare la galleria"#],
    #"Dimmed effects have no equivalent in Prism and are left out on import."#: [#"Los efectos atenuados no tienen equivalente en Prism y se omiten al importar."#, #"Os efeitos esmaecidos não têm equivalente no Prism e são omitidos na importação."#, #"Les effets estompés n'ont pas d'équivalent dans Prism et sont ignorés à l'import."#, #"Abgeblendete Effekte haben keine Entsprechung in Prism und werden beim Import ausgelassen."#, #"Приглушённые эффекты не имеют аналога в Prism и пропускаются при импорте."#, #"Gli effetti attenuati non hanno un equivalente in Prism e vengono omessi all'importazione."#],
    #"Importing…"#: [#"Importando…"#, #"Importando…"#, #"Importation…"#, #"Wird importiert…"#, #"Импорт…"#, #"Importazione…"#],
    #"Loading profiles…"#: [#"Cargando perfiles…"#, #"Carregando perfis…"#, #"Chargement des profils…"#, #"Profile werden geladen…"#, #"Загрузка профилей…"#, #"Caricamento dei profili…"#],
    #"No profiles match."#: [#"Ningún perfil coincide."#, #"Nenhum perfil corresponde."#, #"Aucun profil ne correspond."#, #"Keine passenden Profile."#, #"Нет подходящих профилей."#, #"Nessun profilo corrisponde."#],
    #"Only my devices"#: [#"Solo mis dispositivos"#, #"Só meus dispositivos"#, #"Mes périphériques seulement"#, #"Nur meine Geräte"#, #"Только мои устройства"#, #"Solo i miei dispositivi"#],
    #"Open razerchroma.gallery"#: [#"Abrir razerchroma.gallery"#, #"Abrir razerchroma.gallery"#, #"Ouvrir razerchroma.gallery"#, #"razerchroma.gallery öffnen"#, #"Открыть razerchroma.gallery"#, #"Apri razerchroma.gallery"#],
    #"Profiles from razerchroma.gallery, shared by their makers on r/ChromaProfiles."#: [#"Perfiles de razerchroma.gallery, compartidos por sus autores en r/ChromaProfiles."#, #"Perfis do razerchroma.gallery, compartilhados pelos autores no r/ChromaProfiles."#, #"Profils de razerchroma.gallery, partagés par leurs auteurs sur r/ChromaProfiles."#, #"Profile von razerchroma.gallery, geteilt von ihren Erstellern auf r/ChromaProfiles."#, #"Профили с razerchroma.gallery, опубликованные авторами в r/ChromaProfiles."#, #"Profili da razerchroma.gallery, condivisi dai loro autori su r/ChromaProfiles."#],
    #"Reddit Post"#: [#"Publicación en Reddit"#, #"Post no Reddit"#, #"Publication Reddit"#, #"Reddit-Beitrag"#, #"Пост на Reddit"#, #"Post su Reddit"#],
    #"Search"#: [#"Buscar"#, #"Buscar"#, #"Rechercher"#, #"Suchen"#, #"Поиск"#, #"Cerca"#],
    #"Synapse"#: [#"Synapse"#, #"Synapse"#, #"Synapse"#, #"Synapse"#, #"Synapse"#, #"Synapse"#],
    #"Try Again"#: [#"Reintentar"#, #"Tentar novamente"#, #"Réessayer"#, #"Erneut versuchen"#, #"Повторить"#, #"Riprova"#],
    #"Gallery"#: [#"Galería"#, #"Galeria"#, #"Galerie"#, #"Galerie"#, #"Галерея"#, #"Galleria"#],
]

// MARK: - Keys used in the code

/// Every localizable literal in Sources/Prism: SwiftUI views that take a LocalizedStringKey literal, Prism's own
/// Card / SwitchRow / FieldRow / slider / color helpers, and String(localized:). Literals with interpolation are skipped.
func usedKeys() throws -> [String] {
    let calls = #"(?:\b(?:Text|Button|Picker|Toggle|ColorPicker|TextField|Card|SwitchRow|FieldRow|slider|color|Section)|\.help|\.navigationTitle)"#
    let lit = #""((?:[^"\\]|\\.)*)""#
    let re = try NSRegularExpression(pattern: "(?:" + calls + #"\(\s*|String\(localized:\s*)"# + lit)
    let dir = root.appendingPathComponent("Sources/Prism")
    var keys = Set<String>()
    for name in try FileManager.default.contentsOfDirectory(atPath: dir.path) where name.hasSuffix(".swift") && name != "DeviceCatalog.swift" {
        let text = try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
        let ns = text as NSString
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let k = ns.substring(with: m.range(at: 1))
            if k.contains(#"\("#) || k.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            keys.insert(k.replacingOccurrences(of: #"\""#, with: #"""#).replacingOccurrences(of: #"\\"#, with: #"\"#))
        }
    }
    return keys.sorted { ($0.lowercased(), $0) < ($1.lowercased(), $1) }
}

// MARK: - Check and write

let spec = try NSRegularExpression(pattern: #"%(?:\d+\$)?[@dfs%]|%l{0,2}d"#)
func specifiers(_ s: String) -> [String] {
    let ns = s as NSString
    return spec.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }.sorted()
}
func esc(_ s: String) -> String {
    s.replacingOccurrences(of: #"\"#, with: #"\\"#).replacingOccurrences(of: #"""#, with: #"\""#).replacingOccurrences(of: "\n", with: #"\n"#)
}
func fail(_ msg: String) { FileHandle.standardError.write((msg + "\n").data(using: .utf8)!) }

let keys = try usedKeys()
var problems = keys.filter { table[$0] == nil }.map { "missing translation: \($0)" }
for (k, vals) in table.sorted(by: { $0.key < $1.key }) {
    if vals.count != langs.count { problems.append("\(k): \(vals.count) translations"); continue }
    for (lang, v) in zip(langs, vals) where specifiers(v) != specifiers(k) {
        problems.append("\(lang) \(k): format specifiers differ")
    }
}
if !problems.isEmpty { problems.forEach(fail); exit(1) }

func write(_ lang: String, _ body: String) throws {
    let dir = root.appendingPathComponent("Resources/\(lang).lproj")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try body.write(to: dir.appendingPathComponent("Localizable.strings"), atomically: true, encoding: .utf8)
}
for (i, lang) in langs.enumerated() {
    var body = "/* Generated by Tools/gen_locales.swift. Do not edit. */\n"
    for k in keys { body += "\"\(esc(k))\" = \"\(esc(table[k]![i]))\";\n" }
    try write(lang, body)
}
// English is the development language: keys are the English text.
try write("en", "/* English: keys are the source text. */\n")
let unused = Set(table.keys).subtracting(keys).sorted()
print("\(keys.count) keys × \(langs.count) languages written" + (unused.isEmpty ? "" : "; unused: \(unused)"))
