# Fuente: https://developer.picoxr.com/document/spatial-ui/
# Fecha de consulta: 2026-12-22

SpatialPICO Spatial UI Guide/ 6.3.x

[Overview](https://developer.picoxr.com/document/spatial-ui/overview/?v=6.3.x)

Spatial UI overview

Theme

Button

IconButton

ToggleButton

ToggleIconButton

Link

Divider

Chip

Badge

CheckBox

Switch

Option

Slider

ListItem

TitleBar

ProgressIndicator

PageControl

SegmentControl

SideNavigation

TextField

SearchField

NumberField

TextSelectionAndToolbarProvider

Scroll Indicator

StereoImage

Spatial Window-related

AlertDialog

Toolbar

Sheet

Snack

Menu

Coachmark

DatePicker

TimePicker

Augment

Subwindow

SpatialPopup

TabBar

ExpandableView

Spatial UI overview

Spatial UI includes themes and components. The theme defines the visual style of Spatial Apps and also affects the default behavior of each component. Components are used to flexibly build a complete spatial application.ΓÇï

- For information about the topic, see [Theme](https://developer.picoxr.com/document/spatial-ui/theme).ΓÇï

- For information about components, see:ΓÇï

ΓÇï

Component nameΓÇï

DescriptionΓÇï

[Button](https://developer.picoxr.com/document/spatial-ui/button)ΓÇï

Button is used to respond to user clicks.ΓÇï

[IconButton](https://developer.picoxr.com/document/spatial-ui/icon-button)ΓÇï

IconButton is a control used to respond to user click interactions. Unlike the Button, the content area of IconButton is typically filled with an Icon (it can also be filled with Text), while the content area of Button is usually filled with Text.ΓÇï

[ToggleButton](https://developer.picoxr.com/document/spatial-ui/toggle-button)ΓÇï

ToggleButton is a control with a secondary state that responds to user clicks. Its content area typically contains Text or other composable elements. It is commonly used in scenarios such as creating or adding, and supports configuring leading and trailing icons.ΓÇï

[ToggleIconButton](https://developer.picoxr.com/document/spatial-ui/toggle-icon-button)ΓÇï

ToggleIconButton is a control with a secondary state that responds to user click interactions. Its content area typically contains an Icon component or other composable elements.ΓÇï

[Link](https://developer.picoxr.com/document/spatial-ui/link)ΓÇï

Link is a control without a background or border that responds to user clicks. Its content area is typically text Text or other composable items, and it is commonly used for navigation links, learning more, viewing details, and similar scenarios.ΓÇï

[Divider](https://developer.picoxr.com/document/spatial-ui/divider)ΓÇï

- The Divider is a component used to divide interface areas, and its appearance is typically that of a linear component.ΓÇï

- HorizontalDivider is a component defined by the PICO design guidelines, specifically used to divide interface areas horizontally.ΓÇï

- VerticalDivider is a component in the PICO design guidelines that is specifically used to divide interface areas vertically.ΓÇï

[Chip](https://developer.picoxr.com/document/spatial-ui/chip)ΓÇï

Chip is a control commonly used in label display scenarios. Depending on style and functionality, it includes ButtonChip, ToggleableChip, and RemoveableChip.ΓÇï

[Badge](https://developer.picoxr.com/document/spatial-ui/badge)ΓÇï

- A badge is typically used to display indicators of dynamic information. It can be overlaid on other components as a small icon or number to notify users.ΓÇï

- DotBadge is used as a dot indicator, typically for simple message notifications.ΓÇï

- NumberBadge is used to display numbers.ΓÇï

[CheckBox](https://developer.picoxr.com/document/spatial-ui/check-box)ΓÇï

- CheckBox is a basic control that allows users to select one or more options from a list.ΓÇï

- TriStateCheckbox is a checkbox with three states, suitable for scenarios such as all selected, none selected, or partially selected.ΓÇï

[Switch](https://developer.picoxr.com/document/spatial-ui/switch)ΓÇï

Switch is a basic control used to toggle between two states. It can be used to turn a setting on or off, enable or disable a feature, select an option, and many other scenarios.ΓÇï

[Option](https://developer.picoxr.com/document/spatial-ui/option)ΓÇï

Option is a basic component with a "selected" state. You can combine multiple Option to freely implement "multi-select" and "single-select" scenarios.ΓÇï

[Slider](https://developer.picoxr.com/document/spatial-ui/slider)ΓÇï

- Slider allows users to set attribute values by dragging, in scenarios such as adjusting screen brightness, volume, and similar situations.ΓÇï

- SegmentSlider is a segmented slider that allows users to set attribute values by dragging. It can be used in step-by-step processes or scenarios with multiple nodes.ΓÇï

- SymbolSlider is a slider that allows users to set property values by dragging and includes a symbol. It can be used in scenarios such as adjusting screen brightness or volume, and it can customize the symbol display at the start of the slider.ΓÇï

[ListItem](https://developer.picoxr.com/document/spatial-ui/list-item)ΓÇï

ListItem is a general-purpose information display component for vertical lists and is often used as the content of Column or LazyColumn.ΓÇï

[TitleBar](https://developer.picoxr.com/document/spatial-ui/title-bar)ΓÇï

TitleBar is a title bar control that arranges user-defined styles in the left, center, and right sections of a single row, and provides two modes for centering the title content: absolute centering and relative centering.ΓÇï

[ProgressIndicator](https://developer.picoxr.com/document/spatial-ui/progress-indicator)ΓÇï

- LinearProgressIndicator is a basic linear progress indicator with determinate progress, composed of a background and a foreground. It is non-interactive and is commonly used in scenarios such as "loading content", "file upload", and more.ΓÇï

- CircularProgressIndicator is a basic circular progress control that is commonly used in scenarios such as loading content, file upload, and many other scenarios.ΓÇï

- SymbolicCircularProgressIndicator is a basic circular progress indicator commonly used in scenarios such as loading content, file upload, and other scenarios. It allows you to add custom icons to represent the current progress status.ΓÇï

[PageControl](https://developer.picoxr.com/document/spatial-ui/page-control)ΓÇï

- PageControl is a control that displays a series of horizontal dots to indicate page progress.ΓÇï

- ProgressPageControl is an extension of PageControl that assigns a progress value to each selected point.ΓÇï

[SegmentControl](https://developer.picoxr.com/document/spatial-ui/segment-control)ΓÇï

SegmentControl is a component used to switch between multiple mutually exclusive options. It typically consists of a series of icons or text options arranged side by side, allowing users to modify the display effect by clicking to select one of the options.ΓÇï

[SideNavigation](https://developer.picoxr.com/document/spatial-ui/side-navigation)ΓÇï

SideNavigation is a navigation control used for sidebars. It consists of a top title section and multiple sections, and is commonly used for navigation setup, sidebar menu partitioning, and similar scenarios. Structurally, it can be divided into a header and a navigation area.ΓÇï

[TextField](https://developer.picoxr.com/document/spatial-ui/text-field)ΓÇï

TextField is a component commonly used for text input.ΓÇï

[SearchField](https://developer.picoxr.com/document/spatial-ui/search-field)ΓÇï

SearchField allows users to enter text and trigger a search operation by pressing the search button on the keyboard or by other means.ΓÇï

[NumberField](https://developer.picoxr.com/document/spatial-ui/number-field)ΓÇï

NumberField allows users to create a numeric input box with increment and decrement buttons.ΓÇï

[TextSelectionAndToolbarProvider](https://developer.picoxr.com/document/spatial-ui/text-selection-and-toolbar-provider)ΓÇï

TextSelectionAndToolbarProvider provides configuration for text selection and toolbar colors, which is commonly used in scenarios such as changing the cursor or selection color in a TextField, or displaying a toolbar.ΓÇï

[Scroll Indicator](https://developer.picoxr.com/document/spatial-ui/scroll-indicator)ΓÇï

Scroll Indicator is typically used to visualize scroll progress on pages with long content, helping users perceive the length of the content and their current position, and improving navigation efficiency and user experience.ΓÇï

[Coachmark](https://developer.picoxr.com/document/spatial-ui/coachmark)ΓÇï

Coachmark is a component that displays content based on anchors. Coachmark consists of anchor points and content. CoachmarkBox provides the basic display of anchor points and, together with SimpleCoachmark, RichCoachmark, ImageCoachmark, and others, enables the final display of content.ΓÇï

[DatePicker](https://developer.picoxr.com/document/spatial-ui/date-picker)ΓÇï

- DatePicker is a control for selecting dates.ΓÇï

- DateRangePicker is a component for selecting a range of dates.ΓÇï

[TimePicker](https://developer.picoxr.com/document/spatial-ui/time-picker)ΓÇï

TimePicker is a control for selecting hours, minutes, and seconds.ΓÇï

[ToolBar](https://developer.picoxr.com/document/spatial-ui/tool-bar)ΓÇï

ToolBar is a type of container placed at the bottom center of the WindowContainer that can be used to display additional hint controls.ΓÇï

[AlertDialog](https://developer.picoxr.com/document/spatial-ui/alert-dialog)ΓÇï

An AlertDialog is a component used to interrupt users in order to prompt them, and can include an icon, a title, custom content, and buttons.ΓÇï

[Sheet](https://developer.picoxr.com/document/spatial-ui/sheet)ΓÇï

Sheet is a component used to present popup content and can handle tasks related to popups.ΓÇï

[Augment](https://developer.picoxr.com/document/spatial-ui/augment)ΓÇï

Augment is a container designed to be placed outside the main window and can be used to implement popup effects.ΓÇï

[Subwindow](https://developer.picoxr.com/document/spatial-ui/subwindow)ΓÇï

A Subwindow is a type of container displayed on the left or right side of a window container, and its height always matches that of the window container.ΓÇï

[Snack](https://developer.picoxr.com/document/spatial-ui/snack)ΓÇï

Snack is similar to Android Toast and can be used to display brief informational notifications at the bottom of WindowContainer. It is usually displayed for a few seconds before disappearing automatically. In addition to displaying the main information, it also provides interactive slots that allow customization of interactive behavior.ΓÇï

[Menu](https://developer.picoxr.com/document/spatial-ui/menu)ΓÇï

The menu component displays a list of selectable items as a floating window within the interface. The list content is typically used together with MenuItem, but it can also be fully customized.ΓÇï

[StereoImage](https://developer.picoxr.com/document/spatial-ui/stereo-image)ΓÇï

StereoImage is used to display stereoscopic (3D) images in space. It splits a source image containing left and right eye views according to a specified layout and presents them separately to the left and right eyes. This creates a perception of depth, making it suitable for stereoscopic photos, 3D posters, and more.ΓÇï

[TabBar](https://developer.picoxr.com/document/spatial-ui/tabbar)ΓÇï

StereoImage is used to display standard or stereoscopic images in space. For stereoscopic images, StereoImage splits the image according to a specified layout and presents it separately to the left and right eyes. This creates a perception of depth, making it suitable for stereoscopic photos, 3D posters, and more.ΓÇï

[ExpandableView](https://developer.picoxr.com/document/spatial-ui/expandableview)ΓÇï

ExpandableView is a dual-region layout component for WindowContainer. When collapsed, only the main content is displayed; when expanded, it adjusts the physical window width and shows a fixed-width expansion panel to the right of the main content.ΓÇï

ΓÇï

ΓÇï

Next

Theme

σà│Θù¡

Accept cookies from PICO Developer on this browser?

We use cookies and similar technologies to provide, improve, protect and analyse our websites. Essential cookies are necessary for our site to work as intended.
By clicking "Accept All", you agree to let us use optional cookies for additional purposes, such as analyzing the usage of our websites. If you click "Decline All", we will not use cookies for these additional purposes. Learn more about how we use cookies in our [Cookies Policy](https://developer.picoxr.com/zh/agreement/).

Decline AllAccept All

rangeDom


