use mod_api::{CameraType, ClientHost};

#[derive(Default)]
pub struct Perspective {
    previous: Option<CameraType>,
    requested: Option<CameraType>,
}

impl Perspective {
    pub fn reset(&mut self, host: &dyn ClientHost) {
        if let Some(previous) = self.previous.take()
            && self.requested == Some(host.camera_type())
        {
            host.set_camera_type(previous);
        }
        self.requested = None;
    }

    pub fn update(&mut self, host: &dyn ClientHost, riding: bool) {
        let target = if host.is_down("helium_companion", "snap") {
            Some(CameraType::ThirdPersonFront)
        } else if riding
            && host
                .local_player()
                .and_then(|p| p.entity().vehicle(host))
                .is_some()
        {
            Some(CameraType::ThirdPersonBack)
        } else {
            None
        };
        if target == self.requested {
            return;
        }
        if let Some(view) = target {
            self.previous.get_or_insert_with(|| host.camera_type());
            host.set_camera_type(view);
        } else {
            self.reset(host);
        }
        self.requested = target;
    }
}
