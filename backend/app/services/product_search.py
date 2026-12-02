"""Finding a product by what somebody types (PRD 8, 16).

A product has its name and, when the shop gives one, its name in Amharic.
Every search — the till, the stock lists, the online shop and the
marketplace — matches either, so ጤፍ finds "Teff flour" and "teff" finds a
product named ጤፍ ዱቄት.  One place for it, so no search is left matching one.
"""

from __future__ import annotations

from sqlalchemy import func, or_

from app.models.catalogue import Product


def name_matches(pattern: str):
    """A product whose name, or its name in Amharic, is like [pattern].

    [pattern] is a lower-cased LIKE pattern, ``%`` included.
    """
    return or_(
        func.lower(Product.name).like(pattern),
        func.lower(Product.local_name).like(pattern),
    )
