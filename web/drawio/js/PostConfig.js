/**
 * Copyright (c) 2006-2024, JGraph Holdings Ltd
 * Copyright (c) 2006-2024, draw.io AG
 */
// null'ing of global vars need to be after init.js
window.ICONSEARCH_PATH = null;
window.ICON_SERVICE_PATH = null;

// Dev Notes: guarda a interface do editor em window.devnotesUi (o app usa para
// trocar a aparência e o autoteste para inspecionar o diagrama).
(function () {
	var main = App.main;
	App.main = function (a, b) {
		return main.call(this, a, b || function () {
			var ui = new App(new Editor('0' == urlParams['chrome'] || 'min' == uiTheme,
				null, null, null, '0' != urlParams['chrome']));
			window.devnotesUi = ui;
			return ui;
		});
	};
})();
