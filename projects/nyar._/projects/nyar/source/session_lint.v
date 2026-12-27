namespace nyar;

using nyar;

# A lint service uses the diagnostic query engine but owns its own providers
# and memo table. It can run with no check service or target registered.
class SessionLint {
    _service: SessionService
}

imply SessionLint {
    micro new(workspace: SessionWorkspace) -> Self {
        return SessionLint { _service: SessionService::new(workspace) }
    }

    micro register(mut self, provider: SessionProvider) -> bool {
        return self._service.register(provider)
    }

    micro prepare(mut self, request: SessionRequest) -> SessionPending {
        return self._service.prepare(request)
    }

    micro provider_calls(self) -> usize {
        return self._service.provider_calls()
    }
}
