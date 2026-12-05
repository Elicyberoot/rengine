from django.conf import settings
from django.http import HttpResponse
from django.shortcuts import render
from django.template import RequestContext
from django.utils.module_loading import import_string

import logging  

logger = logging.getLogger(__name__)  

def permission_denied(request):
    logger.warning(f"Permission denied for user {request.user}")
    context = RequestContext(request)
    
    # Applying manually the context processors
    for processor in settings.TEMPLATES[0]['OPTIONS']['context_processors']:
        if isinstance(processor, str):
            processor = import_string(processor)
        context.update(processor(request))
    
    return render(request, 'common/permission_denied.html', context.flatten(), status=403)

def page_not_found(request):
    context = RequestContext(request)
    
    # Applying manually the context processors
    for processor in settings.TEMPLATES[0]['OPTIONS']['context_processors']:
        if isinstance(processor, str):
            processor = import_string(processor)
        context.update(processor(request))
    
    return render(request, 'common/page_not_found.html', context.flatten(), status=404)

def auth_check(request):
    """Subrequest target for nginx auth_request on /media/ (scan results).

    Returns 204 for an authenticated session and 401 otherwise, so scan
    artifacts are never served to anonymous clients.
    """
    if request.user.is_authenticated and request.user.is_active:
        return HttpResponse(status=204)
    return HttpResponse(status=401)
