import pytest

from api import auth


@pytest.fixture(autouse=True)
def sin_cache_de_sesion():
    # Cada prueba arma sus propios tokens y perfiles: la sesión recordada de otra no debe colarse.
    auth.limpiar_cache()
    yield
    auth.limpiar_cache()
