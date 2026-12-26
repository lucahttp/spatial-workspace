<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-design_space-status.md | Fecha de consulta: 2026-12-22 -->

The system provides two space states, Shared Space and Full Space, to meet different experience requirements.
## Shared space
### **Application**

* All windows open by default in Shared Space **** , supporting multiple applications in the same space. Users can use multiple windows from multiple applications simultaneously.
* Android applications are only supported to run in this space state.

### **Environment**
It is possible to maintain a connection to the real world while engaging in immersive work or entertainment. Users can adjust the level of environmental transparency.

## Immersive space
### **Application**

* When an application needs to provide users with a more immersive experience than a "window", you can use Full Space for development. This mode provides an exclusive space for a single application, allowing users to achieve an immersive experience within one app.
* Two types of containers are supported for holding content: WindowContainer and Stage.
   * When the content is expected to be interactive, it is recommended to use WindowContainer.
   * When you want more flexibility in laying out and presenting 3D content and to implement spatial functionality, you can choose the Stage container.
* An application can have multiple Stages, but only one Stage can be opened at a time. The application can configure an immersive mode for each Stage.

### **Environment**
The immersive space supports three immersive modes.

* **Mixed immersion (Mixed)**

   * Application content will be displayed in a fully transparent environment, with no physical boundaries set. From the user's perspective, the environment is real and conforms to natural laws.
   * WindowContainer and Stage content are displayed according to real-world rules. At this time, Stage and windows must follow physical rules, such as occlusion between objects, otherwise users' spatial perception will be disrupted, resulting in a sense of "unreality" or visual confusion.
   * Typical application characteristics: Improves multitasking efficiency, but does not disconnect from the physical environment.
* **Progressive immersion (Progressive)**
   |  |  |
   | --- | --- |
   * Users are allowed to freely adjust their immersion level. Developers are allowed to monitor users' real-time immersion level. The range within which users can adjust their immersion level is restricted. An immersive space is a spherical space with a physical boundary of approximately 1.5 meters.
   * To ensure user safety, when the user leaves the physical boundary, pass-through mode is activated. The app entry is displayed, guiding the user to re-enter the safe physical boundary.
   * WindowContainer has a higher display priority than Stage to ensure that, as the core functional carrier, WindowContainer remains consistently operable and is not affected by environmental interference.
   * Typical application features: Balancing immersion and environmental awareness.
* **Fully immersive**
   |  |  |
   | --- | --- |
   * The user completely enters the application's fully immersive 360-degree space, where the level of immersion cannot be dynamically adjusted, forming a spherical space with a physical boundary of approximately 1.5 meters. The environment is virtual for users, and users accept the "non-real" setting by default.
   * To ensure user safety, when the user leaves the physical boundary, a fully see-through mode is activated, the application entry point is displayed, and the user is guided to re-enter the safe physical boundary.
   * The display priority of WindowContainer is higher than that of Stage to ensure that WindowContainer, as the core component, is always operable and is not disturbed by the environment.
   * Typical application features: Ultimate immersive experience, isolation from real-world distractions.

## Design practice
### **Switch space**

* When you enter immersive space, you will automatically exit shared space. When you exit immersive space, you will automatically enter shared space.
* When you enter immersive space, the system hides content from other applications. You can choose to keep the current application's window visible, allowing it to persist from shared space into immersive space.
* When switching spaces, to ensure that users clearly understand the upcoming space switch and the type of space after the switch, it is necessary to provide users with clear operational expectations (such as entry and exit options). Especially in immersive spaces, clear and prominent exit signs are important cues for user navigation, helping prevent users from becoming lost in the space or feeling overwhelmed.

### **A better spatial experience**
Movement of large objects that occupy a significant portion of the FOV may cause eye discomfort for users. If possible, please try to reduce FOV. If the FOV remains unchanged, consider the following strategies to alleviate eye discomfort:

* Use fade in and fade out effects rather than large linear movements. Instead of moving objects, make them disappear or appear in a directional way.
* Reduce object opacity
* Reduce the contrast of objects
* Avoid situations of continuous movement

