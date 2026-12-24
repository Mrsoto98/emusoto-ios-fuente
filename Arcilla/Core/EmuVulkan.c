#define VK_USE_PLATFORM_METAL_EXT 1
#include <vulkan/vulkan.h>

#include <os/lock.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>

#include "libretro.h"
#include "libretro_vulkan.h"

#include "EmuLog.h"
#include "EmuVulkan.h"

#define FRAMES 2      // marcos en vuelo (índices de sincronización para el núcleo)
#define MAX_SWAP 8    // imágenes de la cadena de presentación
#define MAX_SEMS 16

static struct {
    VkInstance instance;
    VkPhysicalDevice gpu;
    VkDevice device;
    VkQueue queue;
    uint32_t family;
    void *layer;
    VkSurfaceKHR surface;

    VkSwapchainKHR swapchain;
    VkFormat format;
    VkExtent2D extent;
    uint32_t imageCount;
    VkImage images[MAX_SWAP];
    VkSemaphore renderDone[MAX_SWAP];
    bool needsResize;

    VkCommandPool pool;
    VkCommandBuffer cmd[FRAMES];
    VkFence fence[FRAMES];
    bool pending[FRAMES];
    VkSemaphore acquired[FRAMES];
    uint32_t index;

    pthread_mutex_t queueLock;
    struct retro_hw_render_interface_vulkan iface;

    // Lo que el núcleo ha entregado con set_image
    bool hasImage;
    VkImage coreImage;
    VkImageLayout coreLayout;
    VkImageSubresourceRange coreRange;
    uint32_t waitCount;
    VkSemaphore waitSems[MAX_SEMS];
    uint32_t coreCmdCount;
    VkCommandBuffer coreCmds[MAX_SEMS];
    VkSemaphore signalSem;

    bool inited;
    bool ready;
    unsigned presented;
} vk;

static os_unfair_lock screensLock = OS_UNFAIR_LOCK_INIT;
static CGRect dstScreens[2], srcScreens[2];

// MARK: - Interfaz para el núcleo

static void cbSetImage(void *handle, const struct retro_vulkan_image *image, uint32_t count,
                       const VkSemaphore *semaphores, uint32_t srcQueueFamily) {
    (void)handle;
    (void)srcQueueFamily;
    if (!image) return;
    vk.coreImage = image->create_info.image;
    vk.coreLayout = image->image_layout;
    vk.coreRange = image->create_info.subresourceRange;
    vk.coreRange.levelCount = 1;
    vk.coreRange.layerCount = 1;
    vk.hasImage = vk.coreImage != VK_NULL_HANDLE;
    vk.waitCount = 0;
    for (uint32_t i = 0; i < count && vk.waitCount < MAX_SEMS; i++) vk.waitSems[vk.waitCount++] = semaphores[i];
}

static uint32_t cbGetSyncIndex(void *handle) {
    (void)handle;
    return vk.index;
}

static uint32_t cbGetSyncIndexMask(void *handle) {
    (void)handle;
    return (1u << FRAMES) - 1;
}

static void cbSetCommandBuffers(void *handle, uint32_t count, const VkCommandBuffer *cmds) {
    (void)handle;
    vk.coreCmdCount = 0;
    for (uint32_t i = 0; i < count && vk.coreCmdCount < MAX_SEMS; i++) vk.coreCmds[vk.coreCmdCount++] = cmds[i];
}

static void cbWaitSyncIndex(void *handle) {
    (void)handle;
    if (vk.pending[vk.index]) vkWaitForFences(vk.device, 1, &vk.fence[vk.index], VK_TRUE, UINT64_MAX);
}

static void cbLockQueue(void *handle) {
    (void)handle;
    pthread_mutex_lock(&vk.queueLock);
}

static void cbUnlockQueue(void *handle) {
    (void)handle;
    pthread_mutex_unlock(&vk.queueLock);
}

static void cbSetSignalSemaphore(void *handle, VkSemaphore semaphore) {
    (void)handle;
    vk.signalSem = semaphore;
}

// MARK: - Creación

static void setError(char *error, size_t size, const char *text, VkResult result) {
    if (error && size) snprintf(error, size, "%s (VkResult %d)", text, (int)result);
    EmuLog("Vulkan: %s (VkResult %d)", text, (int)result);
}

static bool hasExtension(const VkExtensionProperties *list, uint32_t count, const char *name) {
    for (uint32_t i = 0; i < count; i++)
        if (strcmp(list[i].extensionName, name) == 0) return true;
    return false;
}

static void destroySwapchain(void) {
    if (!vk.device) return;
    for (uint32_t i = 0; i < MAX_SWAP; i++) {
        if (vk.renderDone[i]) vkDestroySemaphore(vk.device, vk.renderDone[i], NULL);
        vk.renderDone[i] = VK_NULL_HANDLE;
    }
    if (vk.swapchain) vkDestroySwapchainKHR(vk.device, vk.swapchain, NULL);
    vk.swapchain = VK_NULL_HANDLE;
    vk.imageCount = 0;
}

static bool createSwapchain(void) {
    VkSurfaceCapabilitiesKHR caps;
    VkResult r = vkGetPhysicalDeviceSurfaceCapabilitiesKHR(vk.gpu, vk.surface, &caps);
    if (r != VK_SUCCESS) {
        EmuLog("Vulkan: no se pudieron leer las capacidades de la superficie (%d)", (int)r);
        return false;
    }
    VkExtent2D extent = caps.currentExtent;
    if (extent.width == UINT32_MAX || extent.width == 0 || extent.height == 0) {
        // Tamaño aún desconocido (vista sin colocar): se intentará en el siguiente marco
        return false;
    }

    uint32_t formatCount = 0;
    vkGetPhysicalDeviceSurfaceFormatsKHR(vk.gpu, vk.surface, &formatCount, NULL);
    VkSurfaceFormatKHR formats[32];
    if (formatCount > 32) formatCount = 32;
    vkGetPhysicalDeviceSurfaceFormatsKHR(vk.gpu, vk.surface, &formatCount, formats);
    VkSurfaceFormatKHR chosen = formatCount ? formats[0] : (VkSurfaceFormatKHR){VK_FORMAT_B8G8R8A8_UNORM, VK_COLOR_SPACE_SRGB_NONLINEAR_KHR};
    for (uint32_t i = 0; i < formatCount; i++) {
        if (formats[i].format == VK_FORMAT_B8G8R8A8_UNORM) {
            chosen = formats[i];
            break;
        }
    }

    uint32_t wanted = caps.minImageCount < 3 ? 3 : caps.minImageCount;
    if (caps.maxImageCount && wanted > caps.maxImageCount) wanted = caps.maxImageCount;
    if (wanted > MAX_SWAP) wanted = MAX_SWAP;

    VkSwapchainKHR old = vk.swapchain;
    VkSwapchainCreateInfoKHR info = {VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR};
    info.surface = vk.surface;
    info.minImageCount = wanted;
    info.imageFormat = chosen.format;
    info.imageColorSpace = chosen.colorSpace;
    info.imageExtent = extent;
    info.imageArrayLayers = 1;
    info.imageUsage = VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
    info.imageSharingMode = VK_SHARING_MODE_EXCLUSIVE;
    info.preTransform = caps.currentTransform;
    info.compositeAlpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
    info.presentMode = VK_PRESENT_MODE_FIFO_KHR;
    info.clipped = VK_TRUE;
    info.oldSwapchain = old;

    VkSwapchainKHR created = VK_NULL_HANDLE;
    r = vkCreateSwapchainKHR(vk.device, &info, NULL, &created);
    // La antigua ya no hace falta pase lo que pase
    vk.swapchain = old;
    destroySwapchain();
    if (r != VK_SUCCESS) {
        EmuLog("Vulkan: no se pudo crear la cadena de imágenes (%d)", (int)r);
        return false;
    }
    vk.swapchain = created;
    vk.format = chosen.format;
    vk.extent = extent;
    vk.imageCount = MAX_SWAP;
    vkGetSwapchainImagesKHR(vk.device, vk.swapchain, &vk.imageCount, vk.images);
    VkSemaphoreCreateInfo si = {VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
    for (uint32_t i = 0; i < vk.imageCount; i++) vkCreateSemaphore(vk.device, &si, NULL, &vk.renderDone[i]);
    EmuLog("Vulkan: cadena de %u imágenes de %ux%u, formato %d", vk.imageCount, extent.width, extent.height, (int)vk.format);
    return true;
}

const void *EmuVulkanCreate(void *metalLayer, const void *negotiationPtr, char *error, size_t errorSize) {
    memset(&vk, 0, sizeof(vk));
    pthread_mutexattr_t attr;
    pthread_mutexattr_init(&attr);
    pthread_mutexattr_settype(&attr, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&vk.queueLock, &attr);
    pthread_mutexattr_destroy(&attr);
    vk.inited = true;
    vk.layer = metalLayer;

    const struct retro_hw_render_context_negotiation_interface_vulkan *neg = negotiationPtr;
    if (neg && neg->interface_type != RETRO_HW_RENDER_CONTEXT_NEGOTIATION_INTERFACE_VULKAN) neg = NULL;

    // Instancia
    VkApplicationInfo app = {VK_STRUCTURE_TYPE_APPLICATION_INFO};
    app.pApplicationName = "emusoto";
    app.pEngineName = "emusoto";
    app.apiVersion = VK_API_VERSION_1_1;
    if (neg && neg->get_application_info) {
        const VkApplicationInfo *coreApp = neg->get_application_info();
        if (coreApp) {
            app = *coreApp;
            app.pNext = NULL;
            if (app.apiVersion < VK_API_VERSION_1_1) app.apiVersion = VK_API_VERSION_1_1;
        }
    }

    uint32_t extCount = 0;
    vkEnumerateInstanceExtensionProperties(NULL, &extCount, NULL);
    VkExtensionProperties exts[128];
    if (extCount > 128) extCount = 128;
    vkEnumerateInstanceExtensionProperties(NULL, &extCount, exts);
    EmuLog("Vulkan: %u extensiones de instancia", extCount);

    const char *wanted[] = {
        VK_KHR_SURFACE_EXTENSION_NAME,
        VK_EXT_METAL_SURFACE_EXTENSION_NAME,
        VK_KHR_PORTABILITY_ENUMERATION_EXTENSION_NAME,
        VK_KHR_GET_PHYSICAL_DEVICE_PROPERTIES_2_EXTENSION_NAME,
    };
    const char *enabled[4];
    uint32_t enabledCount = 0;
    bool portability = false;
    for (uint32_t i = 0; i < 4; i++) {
        if (hasExtension(exts, extCount, wanted[i])) {
            enabled[enabledCount++] = wanted[i];
            if (i == 2) portability = true;
        } else if (i < 2) {
            setError(error, errorSize, "falta una extensión de Vulkan necesaria para la pantalla", VK_ERROR_EXTENSION_NOT_PRESENT);
            EmuLog("Vulkan: falta %s", wanted[i]);
            return NULL;
        }
    }

    VkInstanceCreateInfo ici = {VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
    ici.pApplicationInfo = &app;
    ici.enabledExtensionCount = enabledCount;
    ici.ppEnabledExtensionNames = enabled;
    if (portability) ici.flags |= VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR;
    VkResult r = vkCreateInstance(&ici, NULL, &vk.instance);
    if (r != VK_SUCCESS) {
        setError(error, errorSize, "no se pudo crear la instancia de Vulkan", r);
        return NULL;
    }

    // Superficie sobre la capa de Metal
    VkMetalSurfaceCreateInfoEXT msi = {VK_STRUCTURE_TYPE_METAL_SURFACE_CREATE_INFO_EXT};
    msi.pLayer = metalLayer;
    r = vkCreateMetalSurfaceEXT(vk.instance, &msi, NULL, &vk.surface);
    if (r != VK_SUCCESS) {
        setError(error, errorSize, "no se pudo crear la superficie de dibujo", r);
        EmuVulkanDestroy();
        return NULL;
    }

    // GPU
    uint32_t gpuCount = 0;
    vkEnumeratePhysicalDevices(vk.instance, &gpuCount, NULL);
    if (gpuCount == 0) {
        setError(error, errorSize, "no se encontró la GPU", VK_ERROR_INITIALIZATION_FAILED);
        EmuVulkanDestroy();
        return NULL;
    }
    VkPhysicalDevice gpus[4];
    if (gpuCount > 4) gpuCount = 4;
    vkEnumeratePhysicalDevices(vk.instance, &gpuCount, gpus);
    vk.gpu = gpus[0];
    VkPhysicalDeviceProperties props;
    vkGetPhysicalDeviceProperties(vk.gpu, &props);
    EmuLog("Vulkan: GPU «%s», API %u.%u.%u", props.deviceName, VK_API_VERSION_MAJOR(props.apiVersion),
           VK_API_VERSION_MINOR(props.apiVersion), VK_API_VERSION_PATCH(props.apiVersion));

    // Dispositivo: primero se le deja al núcleo elegir lo que necesita
    if (neg && neg->create_device) {
        struct retro_vulkan_context ctx;
        memset(&ctx, 0, sizeof(ctx));
        VkPhysicalDeviceFeatures features;
        memset(&features, 0, sizeof(features));
        // Azahar ya añade VK_KHR_swapchain por su cuenta: pedirla otra vez la duplicaría
        if (neg->create_device(&ctx, vk.instance, vk.gpu, vk.surface, vkGetInstanceProcAddr, NULL, 0, NULL, 0, &features) &&
            ctx.device) {
            vk.gpu = ctx.gpu ? ctx.gpu : vk.gpu;
            vk.device = ctx.device;
            vk.queue = ctx.queue;
            vk.family = ctx.queue_family_index;
            EmuLog("Vulkan: dispositivo creado por el núcleo (familia %u)", vk.family);
        } else {
            EmuLog("Vulkan: el núcleo no creó el dispositivo; lo crea la app");
        }
    }

    if (!vk.device) {
        uint32_t qCount = 0;
        vkGetPhysicalDeviceQueueFamilyProperties(vk.gpu, &qCount, NULL);
        VkQueueFamilyProperties qprops[16];
        if (qCount > 16) qCount = 16;
        vkGetPhysicalDeviceQueueFamilyProperties(vk.gpu, &qCount, qprops);
        vk.family = UINT32_MAX;
        for (uint32_t i = 0; i < qCount; i++) {
            if (qprops[i].queueFlags & VK_QUEUE_GRAPHICS_BIT) {
                vk.family = i;
                break;
            }
        }
        if (vk.family == UINT32_MAX) {
            setError(error, errorSize, "la GPU no tiene cola de gráficos", VK_ERROR_INITIALIZATION_FAILED);
            EmuVulkanDestroy();
            return NULL;
        }
        uint32_t devExtCount = 0;
        vkEnumerateDeviceExtensionProperties(vk.gpu, NULL, &devExtCount, NULL);
        VkExtensionProperties devExts[256];
        if (devExtCount > 256) devExtCount = 256;
        vkEnumerateDeviceExtensionProperties(vk.gpu, NULL, &devExtCount, devExts);
        const char *devEnabled[2] = {VK_KHR_SWAPCHAIN_EXTENSION_NAME};
        uint32_t devEnabledCount = 1;
        if (hasExtension(devExts, devExtCount, "VK_KHR_portability_subset")) devEnabled[devEnabledCount++] = "VK_KHR_portability_subset";
        float priority = 1.0f;
        VkDeviceQueueCreateInfo qci = {VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
        qci.queueFamilyIndex = vk.family;
        qci.queueCount = 1;
        qci.pQueuePriorities = &priority;
        VkDeviceCreateInfo dci = {VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO};
        dci.queueCreateInfoCount = 1;
        dci.pQueueCreateInfos = &qci;
        dci.enabledExtensionCount = devEnabledCount;
        dci.ppEnabledExtensionNames = devEnabled;
        r = vkCreateDevice(vk.gpu, &dci, NULL, &vk.device);
        if (r != VK_SUCCESS) {
            setError(error, errorSize, "no se pudo crear el dispositivo de Vulkan", r);
            EmuVulkanDestroy();
            return NULL;
        }
        vkGetDeviceQueue(vk.device, vk.family, 0, &vk.queue);
    }

    VkBool32 canPresent = VK_FALSE;
    vkGetPhysicalDeviceSurfaceSupportKHR(vk.gpu, vk.family, vk.surface, &canPresent);
    EmuLog("Vulkan: la cola %s presentar en pantalla", canPresent ? "puede" : "NO puede");

    // Comandos y sincronización de la app
    VkCommandPoolCreateInfo pci = {VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
    pci.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
    pci.queueFamilyIndex = vk.family;
    r = vkCreateCommandPool(vk.device, &pci, NULL, &vk.pool);
    if (r != VK_SUCCESS) {
        setError(error, errorSize, "no se pudo crear el grupo de comandos", r);
        EmuVulkanDestroy();
        return NULL;
    }
    VkCommandBufferAllocateInfo cai = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
    cai.commandPool = vk.pool;
    cai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
    cai.commandBufferCount = FRAMES;
    vkAllocateCommandBuffers(vk.device, &cai, vk.cmd);
    VkFenceCreateInfo fci = {VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
    VkSemaphoreCreateInfo sci = {VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
    for (int i = 0; i < FRAMES; i++) {
        vkCreateFence(vk.device, &fci, NULL, &vk.fence[i]);
        vkCreateSemaphore(vk.device, &sci, NULL, &vk.acquired[i]);
    }
    vk.needsResize = true;

    vk.iface.interface_type = RETRO_HW_RENDER_INTERFACE_VULKAN;
    vk.iface.interface_version = RETRO_HW_RENDER_INTERFACE_VULKAN_VERSION;
    vk.iface.handle = &vk;
    vk.iface.instance = vk.instance;
    vk.iface.gpu = vk.gpu;
    vk.iface.device = vk.device;
    vk.iface.get_device_proc_addr = vkGetDeviceProcAddr;
    vk.iface.get_instance_proc_addr = vkGetInstanceProcAddr;
    vk.iface.queue = vk.queue;
    vk.iface.queue_index = vk.family;
    vk.iface.set_image = cbSetImage;
    vk.iface.get_sync_index = cbGetSyncIndex;
    vk.iface.get_sync_index_mask = cbGetSyncIndexMask;
    vk.iface.set_command_buffers = cbSetCommandBuffers;
    vk.iface.wait_sync_index = cbWaitSyncIndex;
    vk.iface.lock_queue = cbLockQueue;
    vk.iface.unlock_queue = cbUnlockQueue;
    vk.iface.set_signal_semaphore = cbSetSignalSemaphore;
    vk.ready = true;
    EmuLog("Vulkan: listo");
    return &vk.iface;
}

// MARK: - Presentación

void EmuVulkanSetScreens(CGRect dstA, CGRect srcA, CGRect dstB, CGRect srcB) {
    os_unfair_lock_lock(&screensLock);
    dstScreens[0] = dstA;
    srcScreens[0] = srcA;
    dstScreens[1] = dstB;
    srcScreens[1] = srcB;
    os_unfair_lock_unlock(&screensLock);
}

void EmuVulkanNeedsResize(void) {
    vk.needsResize = true;
}

void EmuVulkanForgetImage(void) {
    if (!vk.ready) return;
    pthread_mutex_lock(&vk.queueLock);
    vkDeviceWaitIdle(vk.device);
    pthread_mutex_unlock(&vk.queueLock);
    vk.hasImage = false;
}

static void imageBarrier(VkCommandBuffer cmd, VkImage image, VkImageSubresourceRange range, VkImageLayout from,
                         VkImageLayout to, VkAccessFlags srcAccess, VkAccessFlags dstAccess,
                         VkPipelineStageFlags srcStage, VkPipelineStageFlags dstStage) {
    VkImageMemoryBarrier b = {VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
    b.oldLayout = from;
    b.newLayout = to;
    b.srcAccessMask = srcAccess;
    b.dstAccessMask = dstAccess;
    b.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    b.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    b.image = image;
    b.subresourceRange = range;
    vkCmdPipelineBarrier(cmd, srcStage, dstStage, 0, 0, NULL, 0, NULL, 1, &b);
}

static int32_t clampi(double v, int32_t lo, int32_t hi) {
    int32_t i = (int32_t)(v + 0.5);
    return i < lo ? lo : (i > hi ? hi : i);
}

void EmuVulkanPresent(bool newFrame, unsigned width, unsigned height) {
    if (!vk.ready) return;
    (void)newFrame;

    if (vk.needsResize || !vk.swapchain) {
        vkDeviceWaitIdle(vk.device);
        vk.needsResize = false;
        if (!createSwapchain()) {
            vk.needsResize = true;
            return;
        }
    }

    const uint32_t f = vk.index;
    if (vk.pending[f]) {
        vkWaitForFences(vk.device, 1, &vk.fence[f], VK_TRUE, UINT64_MAX);
        vk.pending[f] = false;
    }
    vkResetFences(vk.device, 1, &vk.fence[f]);

    uint32_t imageIndex = 0;
    VkResult r = vkAcquireNextImageKHR(vk.device, vk.swapchain, UINT64_MAX, vk.acquired[f], VK_NULL_HANDLE, &imageIndex);
    if (r == VK_ERROR_OUT_OF_DATE_KHR) {
        vk.needsResize = true;
        return;
    }
    if (r != VK_SUCCESS && r != VK_SUBOPTIMAL_KHR) {
        EmuLog("Vulkan: fallo al pedir imagen de pantalla (%d)", (int)r);
        return;
    }
    if (r == VK_SUBOPTIMAL_KHR) vk.needsResize = true;

    VkImage target = vk.images[imageIndex];
    VkCommandBuffer cmd = vk.cmd[f];
    vkResetCommandBuffer(cmd, 0);
    VkCommandBufferBeginInfo bi = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
    bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    vkBeginCommandBuffer(cmd, &bi);

    VkImageSubresourceRange colorRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
    imageBarrier(cmd, target, colorRange, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 0,
                 VK_ACCESS_TRANSFER_WRITE_BIT, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT);
    VkClearColorValue black = {{0.0f, 0.0f, 0.0f, 1.0f}};
    vkCmdClearColorImage(cmd, target, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, &black, 1, &colorRange);
    imageBarrier(cmd, target, colorRange, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                 VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_TRANSFER_WRITE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
                 VK_PIPELINE_STAGE_TRANSFER_BIT);

    if (vk.hasImage && width > 0 && height > 0) {
        VkImageLayout coreLayout = vk.coreLayout == VK_IMAGE_LAYOUT_UNDEFINED ? VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL : vk.coreLayout;
        imageBarrier(cmd, vk.coreImage, vk.coreRange, coreLayout, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                     VK_ACCESS_MEMORY_WRITE_BIT, VK_ACCESS_TRANSFER_READ_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,
                     VK_PIPELINE_STAGE_TRANSFER_BIT);

        CGRect dst[2], src[2];
        os_unfair_lock_lock(&screensLock);
        memcpy(dst, dstScreens, sizeof(dst));
        memcpy(src, srcScreens, sizeof(src));
        os_unfair_lock_unlock(&screensLock);

        VkImageBlit regions[2];
        uint32_t regionCount = 0;
        for (int i = 0; i < 2; i++) {
            if (CGRectIsEmpty(dst[i]) || CGRectIsEmpty(src[i])) continue;
            VkImageBlit *b = &regions[regionCount];
            memset(b, 0, sizeof(*b));
            b->srcSubresource = (VkImageSubresourceLayers){VK_IMAGE_ASPECT_COLOR_BIT, vk.coreRange.baseMipLevel, vk.coreRange.baseArrayLayer, 1};
            b->dstSubresource = (VkImageSubresourceLayers){VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1};
            b->srcOffsets[0] = (VkOffset3D){clampi(CGRectGetMinX(src[i]) * width, 0, (int32_t)width), clampi(CGRectGetMinY(src[i]) * height, 0, (int32_t)height), 0};
            b->srcOffsets[1] = (VkOffset3D){clampi(CGRectGetMaxX(src[i]) * width, 0, (int32_t)width), clampi(CGRectGetMaxY(src[i]) * height, 0, (int32_t)height), 1};
            b->dstOffsets[0] = (VkOffset3D){clampi(CGRectGetMinX(dst[i]), 0, (int32_t)vk.extent.width), clampi(CGRectGetMinY(dst[i]), 0, (int32_t)vk.extent.height), 0};
            b->dstOffsets[1] = (VkOffset3D){clampi(CGRectGetMaxX(dst[i]), 0, (int32_t)vk.extent.width), clampi(CGRectGetMaxY(dst[i]), 0, (int32_t)vk.extent.height), 1};
            if (b->srcOffsets[1].x <= b->srcOffsets[0].x || b->srcOffsets[1].y <= b->srcOffsets[0].y ||
                b->dstOffsets[1].x <= b->dstOffsets[0].x || b->dstOffsets[1].y <= b->dstOffsets[0].y) continue;
            regionCount++;
        }
        if (regionCount)
            vkCmdBlitImage(cmd, vk.coreImage, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, target,
                           VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, regionCount, regions, VK_FILTER_LINEAR);

        imageBarrier(cmd, vk.coreImage, vk.coreRange, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, coreLayout,
                     VK_ACCESS_TRANSFER_READ_BIT, 0, VK_PIPELINE_STAGE_TRANSFER_BIT,
                     VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT);
    }

    imageBarrier(cmd, target, colorRange, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
                 VK_ACCESS_TRANSFER_WRITE_BIT, 0, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT);
    vkEndCommandBuffer(cmd);

    // Esperas: la imagen de pantalla y, si las hay, las del núcleo (solo una vez por set_image)
    VkSemaphore waits[MAX_SEMS + 1];
    VkPipelineStageFlags stages[MAX_SEMS + 1];
    uint32_t waitCount = 0;
    waits[waitCount] = vk.acquired[f];
    stages[waitCount++] = VK_PIPELINE_STAGE_TRANSFER_BIT;
    for (uint32_t i = 0; i < vk.waitCount; i++) {
        waits[waitCount] = vk.waitSems[i];
        stages[waitCount++] = VK_PIPELINE_STAGE_ALL_COMMANDS_BIT;
    }
    vk.waitCount = 0;

    VkCommandBuffer cmds[MAX_SEMS + 1];
    uint32_t cmdCount = 0;
    for (uint32_t i = 0; i < vk.coreCmdCount; i++) cmds[cmdCount++] = vk.coreCmds[i];
    vk.coreCmdCount = 0;
    cmds[cmdCount++] = cmd;

    VkSemaphore signals[2];
    uint32_t signalCount = 0;
    signals[signalCount++] = vk.renderDone[imageIndex];
    if (vk.signalSem) {
        signals[signalCount++] = vk.signalSem;
        vk.signalSem = VK_NULL_HANDLE;
    }

    VkSubmitInfo submit = {VK_STRUCTURE_TYPE_SUBMIT_INFO};
    submit.waitSemaphoreCount = waitCount;
    submit.pWaitSemaphores = waits;
    submit.pWaitDstStageMask = stages;
    submit.commandBufferCount = cmdCount;
    submit.pCommandBuffers = cmds;
    submit.signalSemaphoreCount = signalCount;
    submit.pSignalSemaphores = signals;

    pthread_mutex_lock(&vk.queueLock);
    r = vkQueueSubmit(vk.queue, 1, &submit, vk.fence[f]);
    if (r == VK_SUCCESS) {
        vk.pending[f] = true;
        VkPresentInfoKHR pi = {VK_STRUCTURE_TYPE_PRESENT_INFO_KHR};
        pi.waitSemaphoreCount = 1;
        pi.pWaitSemaphores = &vk.renderDone[imageIndex];
        pi.swapchainCount = 1;
        pi.pSwapchains = &vk.swapchain;
        pi.pImageIndices = &imageIndex;
        VkResult pr = vkQueuePresentKHR(vk.queue, &pi);
        if (pr == VK_ERROR_OUT_OF_DATE_KHR || pr == VK_SUBOPTIMAL_KHR) vk.needsResize = true;
    } else {
        EmuLog("Vulkan: fallo al enviar el marco (%d)", (int)r);
    }
    pthread_mutex_unlock(&vk.queueLock);

    if (vk.presented++ == 0) EmuLog("Vulkan: primer marco en pantalla (%ux%u)", width, height);
    vk.index = (f + 1) % FRAMES;
}

void EmuVulkanDestroy(void) {
    if (!vk.inited) return;
    if (vk.device) vkDeviceWaitIdle(vk.device);
    vk.ready = false;
    destroySwapchain();
    if (vk.device) {
        for (int i = 0; i < FRAMES; i++) {
            if (vk.fence[i]) vkDestroyFence(vk.device, vk.fence[i], NULL);
            if (vk.acquired[i]) vkDestroySemaphore(vk.device, vk.acquired[i], NULL);
        }
        if (vk.pool) vkDestroyCommandPool(vk.device, vk.pool, NULL);
        vkDestroyDevice(vk.device, NULL);
    }
    if (vk.surface) vkDestroySurfaceKHR(vk.instance, vk.surface, NULL);
    if (vk.instance) vkDestroyInstance(vk.instance, NULL);
    pthread_mutex_destroy(&vk.queueLock);
    memset(&vk, 0, sizeof(vk));
    EmuLog("Vulkan: cerrado");
}
