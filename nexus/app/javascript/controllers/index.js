// Maintained BY HAND — do not run ./bin/rails stimulus:manifest:update: it
// would re-register the ui/ controllers under "ui--*" identifiers and
// silently disconnect every data-controller reference in the views.
//
// Shell-level UI controllers live under ./ui and keep their short stable identifiers;
// page-owned controllers register beside
// their pages at the top level.

import { application } from "./application"

import ClipboardController from "./ui/clipboard_controller"
application.register("clipboard", ClipboardController)

import CountdownController from "./ui/countdown_controller"
application.register("countdown", CountdownController)

import DropdownController from "./ui/dropdown_controller"
application.register("dropdown", DropdownController)

import LocalTimeController from "./ui/local_time_controller"
application.register("local-time", LocalTimeController)

import SidebarController from "./ui/sidebar_controller"
application.register("sidebar", SidebarController)

import ThemeController from "./ui/theme_controller"
application.register("theme", ThemeController)

import ProviderAuthorizationController from "./provider_authorization_controller"
application.register("provider-authorization", ProviderAuthorizationController)

import SetupSecretController from "./setup_secret_controller"
application.register("setup-secret", SetupSecretController)

import DeploymentController from "./deployment_controller"
application.register("deployment", DeploymentController)

import ModelDefinitionController from "./model_definition_controller"
application.register("model-definition", ModelDefinitionController)

import WorkRefreshController from "./work_refresh_controller"
application.register("work-refresh", WorkRefreshController)

import WorkContentController from "./work_content_controller"
application.register("work-content", WorkContentController)


import ConditionalFieldsController from "./conditional_fields_controller"
application.register("conditional-fields", ConditionalFieldsController)

import UsageExportController from "./usage_export_controller"
application.register("usage-export", UsageExportController)
