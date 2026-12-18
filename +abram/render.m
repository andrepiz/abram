classdef render
    %RENDER Render class implementing user interface to use ABRAM. Object is constructed by parsin
    % input configuration from yaml file or directly from struct types.
    % Rendering is performed calling the rendering() method.
    % -------------------------------------------------------------------------------------------------------------
    %% CHANGELOG
    % 07-07-2026        Andrea Pizzetti        ABRAM v1.8 - Added postpro visualization methods
    % 01-01-2026        Andrea Pizzetti        ABRAM v1.7 - Added footprint, coverage, geometric_albedo, magnitude
    % 30-07-2025        Andrea Pizzetti        ABRAM v1.6 - Added depth map. Added default initialization
    % 29-11-2024        Andrea Pizzetti        ABRAM v1.3 - Added smart calling of submethods to increase efficiency
    % 11-11-2024        Andrea Pizzetti        ABRAM v1.2 - OOP design prototype
    % -------------------------------------------------------------------------------------------------------------
    %% DEPENDENCIES
    % cvt       https://github.com/andrepiz/cvt
    % yaml      https://github.com/MartinKoch123/yaml
    % -------------------------------------------------------------------------------------------------------------

    properties
        light
        body
        camera
        scene
        setting
        cloud
        matrix
        ecr
        ec
        noise
        img        
        radiance
        depth
        smart_calling
        homepath
    end

    properties (Dependent)
        Feff
        spectrum
        gsd
        bodyAngSize
        bodyPxSize
        bodyPxCenter
        conicMat
        conicVec
        conicMask
    end

    properties (Hidden)
        update_parpool
        update_maps
        update_radiometry
        update_spectrum
        update_sectors
        update_methods   
        update_processing
        update_matrix
        time_loading
        time_sampling
        time_integrating
        time_gridding
        time_rendering
        time_processing
    end

    properties (Hidden, Dependent)
        update_render     
        update_image
    end

    methods (Access = public)

        function obj = render(input_args, flag_rendering)
            arguments
                input_args (1,:) = -1
                flag_rendering = false  % Default: do not render
            end
            %RENDER Construct a rendering agent by providing an inputs YML
            %file or a MATLAB struct

            if nargin == 0 || isempty(input_args) || islogical(input_args)
                % Missing inputs

                % Create corresponding classes (defaults)
                warning off
                obj.light   = abram.light  ();
                obj.body    = abram.body   ();
                obj.camera  = abram.camera ();
                obj.scene   = abram.scene  ();
                obj.setting = abram.setting();
                warning on

                % Automatic rendering
                if islogical(input_args)
                    flag_rendering = input_args;
                end
                if flag_rendering
                    warning('render:io','Default render object rendering...')
                else
                    warning('render:io','Default render object initialized...')
                end

            else
                
                if nargin == 1
                    % Default: render
                    flag_rendering = true;  
                end

                % Load inputs
                assert( isnumeric(input_args) || ( isa(input_args, 'string') || isa(input_args, 'char') || isa(input_args, 'struct') ), ...
                'Unsupported input type. Please provide a path to a YML input configuration file or a struct containing the objects data');

                % Check yaml package is available
                if isempty( which('yaml.ReadYaml') )
                    error('render:io','YAML toolbox not found. Please install yaml with git submodule or download it from https://github.com/ewiger/yamlmatlab and add it to the MATLAB path');
                end
    
                % Load inputs
                switch class(input_args)
                    case {'char', 'string'}
                        inputs = yaml.ReadYaml(char(input_args));
                        if isempty(fields(inputs))
                            error('render:io',['YML input configuration file ', char(input_args), ' not found. Please check if the file name is correct and if the file folder has been added to the path'])
                        end
                    case {'struct'}
                        inputs = input_args;
                    otherwise 
                        error('render:io','Plase provide input as either a YML filepath or a MATLAB struct')
                end

                % Create corresponding classes
                obj.light   = abram.light  (inputs);
                obj.body    = abram.body   (inputs);
                obj.camera  = abram.camera (inputs);
                obj.scene   = abram.scene  (inputs);
                obj.setting = abram.setting(inputs);

            end

            % Default properties
            obj.smart_calling = true;
            obj.homepath = abram_home();

            % Set to true the updates to prepare for first rendering
            obj.update_sectors = true;
            obj.update_spectrum = true;
            obj.update_maps = true;
            obj.update_radiometry = true;
            obj.update_parpool = true;
            obj.update_methods = true;
            obj.update_processing = true;

            % If smart calling is activated, perform a pre-rendering to
            % fill the render object
            if obj.smart_calling && flag_rendering
                obj = obj.rendering();
            end
        end

    end

    methods
        %% SETTERS
        function obj = setInputObj(obj, objInput)
            arguments
                obj
                objInput (1,1) {isa(objInput, 'CRenderInput')}
            end

            % Get subclass type and assign to corresponding field name
            type_split = split(class(objInput), '.');
            type = type_split{2};
            try
                assert(isprop(obj, type), 'ERROR: render class does not have %s property!', type)
                obj.(type) = objInput;
            catch ME
                warning('Input setter failed due to: %s', string(ME.message) );
            end
        end

        function obj = set.light(obj, objInput)
            if ~isempty(obj.light)
                obj.update_spectrum = update_flag_trigger(obj.light, objInput, obj.update_spectrum);
            end
            obj.light = objInput;
        end

        function obj = set.setting(obj, objInput)
            if ~isempty(obj.setting)
                obj.update_parpool = update_flag_trigger(obj.setting, objInput, obj.update_parpool, {'general'});
                obj.update_sectors = update_flag_trigger(obj.setting, objInput, obj.update_sectors, {'discretization','sampling'});
                obj.update_methods = update_flag_trigger(obj.setting, objInput, obj.update_methods, {'culling','integration'});
                obj.update_matrix = update_flag_trigger(obj.setting, objInput, obj.update_matrix, {'gridding','reconstruction'});
                obj.update_processing = update_flag_trigger(obj.setting, objInput, obj.update_processing, {'saving'});
            end
            obj.setting = objInput;
        end

        function obj = set.body(obj, objInput)   
            if ~isempty(obj.body)
                obj.update_maps = update_flag_trigger(obj.body, objInput, obj.update_maps, {'maps'});
                obj.update_radiometry = update_flag_trigger(obj.body, objInput, obj.update_radiometry, {'radiometry'}) | ...
										(isempty(obj.body.maps.albedo.filename) & update_flag_trigger(obj.body, objInput, obj.update_radiometry, {'albedo'})) | ...
                                        update_flag_trigger(obj.body, objInput, obj.update_radiometry, {'albedo_type'});
                obj.update_sectors = update_flag_trigger(obj.body, objInput, obj.update_sectors, {'radius','lon_lims','lat_lims'});
                obj.update_spectrum = update_flag_trigger(obj.body.radiometry, objInput.radiometry, obj.update_spectrum, {'type'});
            end
            obj.body = objInput;
        end

        function obj = set.camera(obj, objInput)    
            if ~isempty(obj.camera)
                obj.update_spectrum = update_flag_trigger(obj.camera, objInput, obj.update_spectrum, {'QExT'});
                obj.update_sectors = update_flag_trigger(obj.camera, objInput, obj.update_sectors, {'fov'});
                obj.update_radiometry = update_flag_trigger(obj.camera, objInput, obj.update_radiometry, {'fNum','f','distortion'}) || ...
                                        (~isempty(obj.body.radiometry.type) & obj.update_spectrum); % radiometry parameters are different if type is not empty and camera spectrum changes
                obj.update_processing = update_flag_trigger(obj.camera, objInput, obj.update_processing, {'tExp','G_AD','noise','fwc','offset','amplification'}) | obj.update_spectrum;
            end
            obj.camera = objInput;
        end

        function obj = set.scene(obj, objInput)  
            if ~isempty(obj.scene)
                obj.update_sectors = update_flag_trigger(obj.scene, objInput, obj.update_sectors);
            end
            obj.scene = objInput;
        end

        %% GETTERS
        function res = get.update_render(obj)    
            res = obj.update_maps || obj.update_radiometry || obj.update_parpool || obj.update_sectors || obj.update_methods;
        end

        function res = get.update_image(obj)
            res = obj.update_render || obj.update_matrix || obj.update_processing;
        end
        
        function res = get.gsd(obj)
            % Ground sampling distance at nadir
            res = 2*obj.altitude*tan(obj.camera.ifov/2); 
        end

        function res = get.bodyAngSize(obj)
            % Angular size of the body 

            if isempty(obj.body.maps.displacement.F) || obj.scene.d_body2cam > max(obj.body.radius)
                % Using the body radius when there is no displacement map or
                % the camera distance is larger than the body radius
                Rbody = max(obj.body.radius);
            else
                % In close range we compute the real body radius at nadir
                Rbody = obj.bodyRadiusAtNadir;
            end
            [bodyTangencyAngle, bodyBearingAngle] = find_sphere_tangent_angle(obj.scene.d_body2cam, Rbody); 
            % Otherwise using the radius at the nadir point 
            res = 2*max(bodyBearingAngle); 
        end

        function res = get.bodyPxSize(obj)
            % Px size of the body
            res = 2*obj.camera.f./obj.camera.muPixel.*tan(obj.bodyAngSize/2);
        end

        function res = get.bodyPxCenter(obj)
            % Return the image coordinates of the body geometric center 
            res = obj.camera.K([1 2],:)*obj.scene.dir_cam2body_CAM./obj.scene.dir_cam2body_CAM(3);
        end

        function res = get.conicMat(obj)
            % Return the conic as a matrix     
            if length(obj.body.radius) == 1
                res = sphere2conicMat([0;0;0], obj.scene.pos_body2cam_CSF, obj.scene.dcm_CSF2CAM, obj.camera.K, obj.body.radius);
            else
                res = ellipsoid2conicMat([0;0;0], obj.scene.pos_body2cam_CSF, obj.scene.dcm_CSF2CAM, obj.camera.K, obj.body.radius);
            end
        end

        function res = get.conicVec(obj)
            % Return the conic as a vector             
            res = conicMat2conicVec(obj.conicMat);
        end
        
        function res = get.conicMask(obj)
            % Return the conic as a boolean mask
        
            [X, Y] = meshgrid(1:obj.camera.res_px(1), 1:obj.camera.res_px(2));
            conic = obj.conicVec;
            A = conic(1);
            B = conic(2);
            C = conic(3);
            D = conic(4);
            E = conic(5);
            F = conic(6);
            conicValue = A*X.^2 + ...
                         B*X.*Y + ...
                         C*Y.^2 + ...
                         D*X + ...
                         E*Y + F;
            res = conicValue <= 0;
        end
        
        function res = get.Feff(obj)
            % Effective radiant flux density used for HIL optical facility
            res = obj.ecr * obj.camera.ecr2Feff;
        end

        function res = get.depth(obj)
            % Depth map from coordinates point cloud
            res = abram.render.depthImage(obj.cloud, obj.body, obj.camera, obj.setting);
        end

        function res = get.radiance(obj)
            % Radiance map from the raw collected power matrix,
            % dividing for the collecting area (pupil) and the solid angle
            % of each pixel
            omegaPixel = mean(obj.camera.muPixel(1)*obj.camera.muPixel(2) ./ obj.camera.f.^2);
            P = obj.matrix.values.*obj.matrix.adim.*reshape(obj.light.L.values, 1, 1, []);
            P(P == 0) = nan;
            res = P ./ (obj.camera.Apupil * omegaPixel);
        end
        
        %% RENDERING
        function obj = rendering(obj)
            %RENDERING Render the scene
            
            verbose = obj.setting.general.verbose;

            if verbose; fprintf('\n### RENDERING STARTED ###'); end

            if verbose; fprintf('\n+++ Loading data +++'); end, tic, 
            obj = obj.getParPool(); 
            obj = obj.loadMaps(); 
            obj.time_loading = toc;
            if verbose; fprintf('\n...CPU time: %f sec', obj.time_loading); end

            if verbose; fprintf('\n+++ Sampling points +++'); end, tic, 
            obj = obj.setSpectrum();
            obj = obj.sampleSectors();
            obj.time_sampling = toc;
            if verbose; fprintf('\n...CPU time: %f sec', obj.time_sampling); end

            if verbose; fprintf('\n+++ Integrating reflection +++'); end, tic, 
            obj = obj.coeffCloud(); 
            obj.time_integrating = toc;
            if verbose; fprintf('\n...CPU time: %f sec', obj.time_integrating); end

            if verbose; fprintf('\n+++ Direct gridding +++'); end, tic, 
            obj = obj.directGridding(); 
            obj.time_gridding = toc;
            if verbose; fprintf('\n...CPU time: %f sec', obj.time_gridding); end

            if verbose; fprintf('\n+++ Process image +++'); end, tic, 
            obj = obj.processImage();
            abram.render.saveImage(obj.img, obj.setting);
            obj.time_processing = toc;
            if verbose; fprintf('\n...CPU time: %f sec', obj.time_processing); end

            obj.time_rendering = obj.time_sampling + obj.time_integrating + obj.time_gridding;
            if verbose; fprintf('\n### FINISHED IN %f SEC ###\n', obj.time_loading + obj.time_rendering + obj.time_processing); end

            % Set to false the updates to prepare for next rendering
            obj.update_sectors = false;
            obj.update_spectrum = false;
            obj.update_maps = false;
            obj.update_radiometry = false;
            obj.update_parpool = false;
            obj.update_methods = false;
            obj.update_matrix = false;
            obj.update_processing = false;

            if nargout == 0
                warning('The object is not returned as output to the rendering method. Call obj = obj.rendering() to save rendering data inside obj.')
            end
        end

        function obj = getParPool(obj)
            if obj.update_parpool || ~obj.smart_calling
                obj.setting = abram.render.getParPool(obj.setting);
            else
                if obj.setting.general.verbose; fprintf('\n   smart calling: no change detected, skipping parpool loading...'); end 
            end
        end

        function obj = loadMaps(obj)
            if obj.update_maps || ~obj.smart_calling
                obj.body = abram.body.loadMaps(obj.body, obj.setting);
            else
                if obj.setting.general.verbose; fprintf('\n   smart calling: no change detected, skipping maps loading...'); end 
            end
        end

        function obj = setSpectrum(obj)
            if obj.update_spectrum || ~obj.smart_calling
                obj.light = obj.light.integrateRadiance(obj.camera.QExT);
                obj.body = obj.body.setRadiometryParameters(obj.camera.QExT);
            else
                if obj.setting.general.verbose; fprintf('\n   smart calling: no change detected, skipping spectrum setting...'); end 
            end
        end

        function obj = sampleSectors(obj)
            if obj.update_sectors || ~obj.smart_calling
                obj.body = abram.body.sampleSectors(obj.body, obj.camera, obj.scene, obj.setting);
            else
                if obj.setting.general.verbose; fprintf('\n   smart calling: no change detected, skipping sectors sampling...'); end 
            end
        end

        function obj = coeffCloud(obj)
            if obj.update_render || ~obj.smart_calling
                obj.cloud = abram.render.coeffCloud(obj.light, obj.body, obj.camera, obj.scene, obj.setting);
                obj.update_matrix = true;
            else
                if obj.setting.general.verbose; fprintf('\n   smart calling: no change detected, skipping cloud generation...'); end 
            end
        end

        function obj = directGridding(obj)
            if obj.update_matrix || ~obj.smart_calling
                obj.matrix = abram.render.directGridding(obj.cloud, obj.body, obj.camera, obj.scene, obj.setting);
            else
                if obj.setting.general.verbose; fprintf('\n   smart calling: no change detected, skipping direct gridding...'); end
            end
        end

        function obj = processImage(obj)
            if obj.update_image || ~obj.smart_calling
                [obj.img, obj.noise, obj.ec, obj.ecr] = abram.render.processImage(obj.matrix, obj.light, obj.camera, obj.setting);
            else
                if obj.setting.general.verbose; fprintf('\n   smart calling: no change detected, skipping image processing...'); end
            end
        end

        %% UTILS
        function [lonMin, lonMax, latMin, latMax] = footprint(obj)
            % Compute the longitude/latitude boundaries in IAU frame

            % Extract data
            pos_cam2sec_CAM = obj.cloud.coords(:, obj.cloud.ixsInFov);
            if isempty(pos_cam2sec_CAM)
                pos_cam2sec_CAM = obj.cloud.coords(:, any(~isnan(obj.cloud.coords), 1));
            end
            pos_body2sec_IAU = obj.scene.dcm_CSF2IAU*obj.scene.pos_body2cam_CSF + obj.scene.dcm_CAM2IAU*pos_cam2sec_CAM;
            sph_body2sec = sph_coord_fast(pos_body2sec_IAU);
            lon_IAU = sph_body2sec(2, :);
            lat_IAU = sph_body2sec(3, :);

            % Convex hull
            hull_idx = convhull(pos_body2sec_IAU');
            hull_vertices = unique(hull_idx(:));
            lon_hull = lon_IAU(hull_vertices);
            lat_hull = lat_IAU(hull_vertices);
            
            % For longitude wrapping:
            lon_hull_wrapped = mod(lon_hull, 2*pi);
            lon_span = max(lon_hull_wrapped) - min(lon_hull_wrapped);
            if lon_span < pi
                lonMin = min(lon_hull_wrapped);
                lonMax = max(lon_hull_wrapped);
            else
                % Find largest gap and take complement interval for limiting longitudes
                sorted_lon = sort(lon_hull_wrapped);
                diff_lon = diff([sorted_lon, sorted_lon(1)+2*pi]);
                [~, idx_gap] = max(diff_lon);
                lonMin = mod(sorted_lon(idx_gap+1), 2*pi);
                lonMax = mod(sorted_lon(idx_gap), 2*pi);
            end
            latMin = min(lat_hull);
            latMax = max(lat_hull);
        end

        function img = coverage(obj)
            
            % Extract data
            pos_cam2sec_CAM = obj.cloud.coords(:, obj.cloud.ixsActive);
            if isempty(pos_cam2sec_CAM)
                pos_cam2sec_CAM = obj.cloud.coords(:, any(~isnan(obj.cloud.coords), 1));
            end
            pos_body2sec_IAU = obj.scene.dcm_CSF2IAU*obj.scene.pos_body2cam_CSF + obj.scene.dcm_CAM2IAU*pos_cam2sec_CAM;
            sph_body2sec = sph_coord_fast(pos_body2sec_IAU);
            lon_IAU = sph_body2sec(2, :);
            lat_IAU = sph_body2sec(3, :);

            % Use albedo map as underlayer
            if isempty(obj.body.maps.albedo.filename)

                gsd_cam = max(obj.gsd);
                gsd_sampling = 2*min(diff(obj.body.lon_lims)/obj.body.sampling.nlon, diff(obj.body.lat_lims)/obj.body.sampling.nlat)*max(obj.body.radius);

                res_lonlat = min(gsd_cam, gsd_sampling)/min(obj.body.radius);
                npx_map = min(1024, round(pi/res_lonlat));
                img_texture = obj.body.albedo*ones(npx_map, 2*npx_map);
                lonMin = -pi;
                lonMax = pi;
                latMin = -pi/2;
                latMax = pi/2;
            else
                lonMin = obj.body.maps.albedo.limits(1,1);
                lonMax = obj.body.maps.albedo.limits(1,2);
                latMin = obj.body.maps.albedo.limits(2,1);
                latMax = obj.body.maps.albedo.limits(2,2);

                % Resize texture image such that one pixel is at least equal to
                % the minimum between the gsd of the camera or 2 times the gsd of the sampling
                gsd_texture = max(obj.body.maps.albedo.res_lonlat)*max(obj.body.radius);
                gsd_cam = max(obj.gsd);
                gsd_sampling = 2*min(diff(obj.body.lon_lims)/obj.body.sampling.nlon, diff(obj.body.lat_lims)/obj.body.sampling.nlat)*max(obj.body.radius);

                img_texture = imresize(flip(obj.body.maps.albedo.F.Values./obj.body.maps.albedo.max, 1), gsd_texture/min(gsd_cam, gsd_sampling));
            end
   
            img = overlayTextureMask(img_texture, lonMin, lonMax, latMin, latMax, lon_IAU, lat_IAU);
        end

        function R = bodyRadiusAtNadir(obj)
            % Compute the body radius at nadir, when the displacement map is
            % available, or the ellipsoidal radius when it is not 
            lon_IAU = obj.scene.sph_body2cam_IAU(2);
            lat_IAU = obj.scene.sph_body2cam_IAU(3);
            Rbody = find_triaxial_radius(lon_IAU, lat_IAU, obj.body.radius);
            if ~isempty(obj.body.maps.displacement.F)
                dh = obj.body.maps.displacement.adim*obj.body.maps.displacement.F(lat_IAU, lon_IAU);
                if isnan(dh)
                    warning('abram:render','The longitude and latitude of the camera is outside the displacement map boundaries. The body radius will be provided equal to the spherical/ellipsoidal radius.')
                    dh = 0;
                end
            else
                dh = 0;
            end
            R = Rbody + dh;
        end

        function h = altitude(obj)
            % Compute the altitude using the real body radius at nadir
            h = obj.scene.d_cam2body - obj.bodyRadiusAtNadir;
        end

        function [pGeom, pGeomMinMax] = geometric_albedo(obj, radius_reference, number_points)
            % Numerically compute the geometric albedo from the object by
            % rendering it at a very far range and with zero phase angle
            
            objCopy = obj;
            if ~exist("number_points","var")
                number_points = 5e5;
            end
            if ~exist("radius_reference","var")
                % Find reference radius
                Afrontal = ellipsoidFrontalArea(objCopy.body.radius, objCopy.scene.dir_body2cam_IAU);
                Rref = sqrt(Afrontal/pi);
            else
                Rref = radius_reference;
            end

            % Find distance such that the body spans 1 px
            range = max(opr2range(1, Rref, obj.camera.f, obj.camera.muPixel),[],'all');

            % Render object at far range, along boresight and at zero phase angle, 
            % setting the light position at the observer position.
            objCopy.scene.d_body2cam = range;
            objCopy.scene.pos_body2light_IAU = objCopy.scene.pos_body2cam_IAU;
            objCopy.scene.rpy_CAMI2CAM = [0; 0; 0];

            % Set new object rendering setting
            objCopy.setting.discretization.method = 'fixed';
            objCopy.setting.discretization.np = number_points;    % to not undersampling too much
            objCopy.setting.reconstruction.granularity = 1;    % not needed

            % Rendering without processing image
            objCopy = objCopy.getParPool(); objCopy = objCopy.loadMaps(); objCopy = objCopy.setSpectrum();
            objCopy = objCopy.sampleSectors(); objCopy = objCopy.coeffCloud(); objCopy = objCopy.directGridding(); 

            % Geometric albedo definition: ratio of intensity scattered
            % back to the source by the sphere to the one that would
            % scatter back a lambertian lossless disk
            % Ilossless = psi(alpha)*R^2
            % Itrue = PL*L/omega
            PLobj = sum(objCopy.matrix.values, "all")*objCopy.matrix.adim;

            PLR2lossless = objCopy.camera.Apupil*cos(objCopy.scene.ang_offpoint)/(range^2)*pi*(objCopy.light.radius^2)/(objCopy.scene.d_body2light^2);
            PLlosslessref = (Rref)^2*PLR2lossless;
            if ~isempty(objCopy.body.maps.displacement.F)
                dhMax = objCopy.body.maps.displacement.max*objCopy.body.maps.displacement.adim;
                dhMin = objCopy.body.maps.displacement.min*objCopy.body.maps.displacement.adim;
                PLlosslessdiskmax = (Rref + dhMax)^2*PLR2lossless;
                PLlosslessdiskmin = (Rref + dhMin)^2*PLR2lossless;
            else
                PLlosslessdiskmax = PLlosslessref;
                PLlosslessdiskmin = PLlosslessref;
            end
            pGeom = PLobj/PLlosslessref;                
            pGeomMinMax = [PLobj/PLlosslessdiskmax, PLobj/PLlosslessdiskmin];
        end

        function [mag_pcr, mag_flux] = magnitude(obj)
            % Compute the apparent magnitude in the Vega system
            % from the photon flux considering as reference photon flux 
            % (zero magnitude point) the Vega photon flux in the same
            % weighted bandwidth

            % reference (Vega) spectrum-weighted signal
            [flux_density_mag0_all, pcr_density_mag0_all] = vega_flux(obj.camera.QExT.lambda_min, obj.camera.QExT.lambda_max, obj.camera.QExT.values);

            % rendered spectrum-weighted signal in photon count rate density
            pcr_density_abram = sum(obj.ecr(:))./obj.camera.Apupil;
            pcr_density_mag0 = sum(pcr_density_mag0_all);
            mag_pcr = -2.5*log10(pcr_density_abram./pcr_density_mag0);
            if ~isfinite(mag_pcr)
                mag_pcr = nan;
            end

            % rendered spectrum-weighted signal in flux density
            flux_density_abram = sum(obj.matrix.values(:)*obj.matrix.adim*sum(obj.light.L.values.*obj.camera.QExT.values))./obj.camera.Apupil;
            flux_density_mag0 = sum(flux_density_mag0_all);
            mag_flux = -2.5*log10(flux_density_abram./flux_density_mag0);
            if ~isfinite(mag_flux)
                mag_flux = nan;
            end
        end

        function tExp = optimalExposureTime(obj)
           % Find the exposure time to have a well-exposed picture, defined 
           % as a picture taken with a exposure time such
           % that the most illuminated pixel fills the well or reach saturation
           ecrMax = max(obj.ecr(:));
           if ecrMax > 0
               tExpWell = obj.camera.fwc/ecrMax;
               tExpSat = (2^obj.setting.saving.depth-1)/(ecrMax*obj.camera.G_AD*obj.camera.digitalGain);
               tExp = min(tExpWell, tExpSat);
           else
               tExp = nan;
           end
        end

        function [ee, pattern] = ensquaredEnergy(obj)
           % Find the ensquared energy in a pixel, defined 
           % as the percentage of total signal collected in the central pixel 
           % of a collimated spot beam with respect to the total signal
           objCopy = obj;

           warning off
           objCopy.body = abram.body(); % unit albedo sphere
           warning on
           
           % Setting a well-exposed collimated light beam
           objCopy.camera.uv_upperLeftPixel = [0, 0];
           objCopy.scene.rpy_CAMI2CAM = [0; 0; 0];
           objCopy.scene.d_body2cam = opr2range(0.01, objCopy.body.radius, objCopy.camera.f, mean(objCopy.camera.muPixel));

           % Turn off all the noises other than the aberration
           objCopy.camera.noise.blooming.flag = false;
           objCopy.camera.noise.readout.flag = false;
           objCopy.camera.noise.prnu.flag = false;
           objCopy.camera.noise.dark.flag = false;
           objCopy.camera.noise.shot.flag = false;

           objCopy = objCopy.rendering(); 
           objCopy.camera.tExp = 0.99*objCopy.optimalExposureTime;
           objCopy = objCopy.rendering(); 
           
           pattern = objCopy.ec(objCopy.ec>0);
           pattern = reshape(pattern/max(pattern), sqrt(numel(pattern)), sqrt(numel(pattern)));      
           ee = max(pattern(:))/sum(pattern(:));
           
           %figure(), imagesc(mat), colorbar()
        end

        function res = snr(obj, ec_signal, ec_noise)
            % Compute the image SNR, considering signal and/or noise inputs.
            % If only ec_signal is provided, the obj.ec matrix will be considered
            % as noise (denominator). If only ec_noise is provided, the obj.ec matrix will
            % be considered as signal (numerator). 

            if ~exist("ec_signal", "var")
                ec_signal = obj.ec;
            elseif isempty(ec_signal)
                ec_signal = obj.ec;
            end
            if ~exist("ec_noise", "var")
                ec_noise = obj.ec;
            elseif isempty(ec_noise)
                ec_noise = obj.ec;
            end

            res = 20*log10(ec_signal./ec_noise);
            res(isinf(res)) = nan;
        end

        %% I/O
        function to_yml(obj, filename_yml, format)
            % Create an inputs file in yml format using different
            % formats copying the current properties
            % of the object 
            if ~exist("filename_yml", "var")
                filename_yml = 'inputs.yml';
            end
            if ~exist("format", "var")
                format = 'abram';
            end
            
            fields_to_yml(filename_yml, format, obj.light, obj.body, obj.camera, obj.scene, obj.setting)
        end

        %% VISUALIZE
        function fh = postpro(obj, fh, flag_display_original, flag_zoom_and_center)
            % Visualize the rendered image and optionally zoom on the
            % target location
            if isempty(obj.img)
                error('Please first render the image by calling the rendering method.')
            end

            if ~exist('flag_display_original','var')
                flag_display_original = false;
            end
            if ~exist('flag_zoom_and_center','var')
                flag_zoom_and_center = false;
            end
            
            flag_create_figure = true;
            if exist('fh','var')
                flag_create_figure = false;
                if ~isa(fh,'matlab.ui.Figure')
                    if isempty(fh)
                        flag_create_figure = true;
                    else
                        error('abram:render','Please input a figure handle.')
                    end
                end
            end
            if flag_create_figure
                fh = figure('name','ABRAM Image');
                hold on
                xlabel('u [px]')
                ylabel('v [px]')
                xlim([0 obj.camera.res_px(1)]) 
                ylim([0 obj.camera.res_px(2)])   
                cb = colorbar;
                cb.Label.String = ['DN_{',num2str(obj.setting.saving.depth),'}'];
                imagesc(obj.img)
                set(gca(), 'YDir','reverse')
                axis image
                colormap('gray')
            else
                imagesc(obj.img, 'Parent', fh.CurrentAxes)
                if flag_display_original
                    set(fh, 'color', 'w','Units','pixels','Position', [0 0 obj.camera.res_px(1) obj.camera.res_px(2)]);
                    axis(gca(),'off')
                    colorbar(gca(), 'off')
                    set(gca(),'units','normalized','Position', [0 0 1 1],'Color','k','XColor','none','YColor','none','Box','off');  % Fill entire figure
                end
            end
            clim([0, 2^obj.setting.saving.depth-1])
            
            if flag_zoom_and_center
                xlim(max(0, min(obj.camera.res_px(1), obj.bodyPxCenter(1) + (max(2, obj.bodyPxSize(1))*[-1 1]))))
                ylim(max(0, min(obj.camera.res_px(2), obj.bodyPxCenter(2) + (max(2, obj.bodyPxSize(2))*[-1 1]))))
            end
        end

        function [active, infov, observable, lit] = postpro_visibility(obj)
            % Check visibility of the scenario in terms of FOV, geometry observability
            % and illumination from the sun
            [latMidGrid_CSF, lonMidGrid_CSF] = meshgrid(obj.body.sampling.latMid_CSF, obj.body.sampling.lonMid_CSF);
            [active, infov, observable, lit] = get_sphere_visibility_masks(latMidGrid_CSF, lonMidGrid_CSF, ...
                    obj.scene.pos_cam2body_CSF, obj.scene.pos_light2body_CSF, obj.scene.dcm_CSF2CAM, ...
                    obj.body.radius, obj.camera.fov, obj.setting.general.workers, true);   
        end

        function fh = postpro_saturation(obj)
            % Image segmentation based on pixel saturation status
            if isempty(obj.img)
                error('Please first render the image by calling the rendering method.')
            end
            [x_pixel, y_pixel] = meshgrid([1:obj.camera.res_px(1)], [1:obj.camera.res_px(2)]);
            % Maximum exposure time to avoid saturation
            tSat_pixel = obj.camera.fwc./obj.ecr;
            tSat_pixel(tSat_pixel == inf) = nan;
            % Segmentation masks
            tSat_segmentation_mask = tSat_pixel;
            tSat_segmentation_mask(obj.camera.tExp < tSat_segmentation_mask) = 1;
            tSat_segmentation_mask(obj.camera.tExp >= tSat_segmentation_mask) = 2;
            tSat_segmentation_mask(isnan(tSat_pixel)) = 0;
            fh = figure();
            grid on, hold on
            surf(x_pixel, y_pixel, tSat_segmentation_mask, 'EdgeColor','none')
            set(gca,'YDir','reverse')
            colormap('parula')
            col = colorbar;
            col.Ticks = [0 1 2];
            col.TickLabels = {'Not Active','Not Saturated','Saturated'};
            xlabel('u [px]')
            ylabel('v [px]')
            title('Pixel saturation');
            pbaspect([1, 1, 10])
            xlim([0 obj.camera.res_px(1)]) 
            ylim([0 obj.camera.res_px(2)])
        end

        function fh = postpro_scene(obj)
            % Plot scene geometry in 3D
            R_frames2ref(:,:,1) = eye(3);
            R_frames2ref(:,:,2) = obj.scene.dcm_CSF2IAU';
            R_frames2ref(:,:,3) = obj.scene.dcm_CSF2CAMI';
            R_frames2ref(:,:,4) = obj.scene.dcm_CSF2CAM';
            R_pos_ref = 3*[zeros(3, 2), obj.scene.dir_body2cam_CSF, obj.scene.dir_body2cam_CSF];
            v_ref = 1.5*[obj.scene.dir_body2light_CSF, obj.scene.dir_body2cam_CSF];
            v_pos_ref = zeros(3, 2);
            fh  = figure(); 
            grid on; hold on; axis equal
            plot_frames_and_vectors(R_frames2ref, R_pos_ref, v_ref, v_pos_ref, fh, {'CSF','IAU','CAMI','CAM'},{'light','cam'});
            [xS, yS, zS] = sphere(100);
            surf(0.3*xS, 0.3*yS, 0.3*zS,'FaceColor',[0.8 0.8 0.8],'EdgeColor','none','AlphaData',0.4);
            cameratoolbar
            xlabel('x')
            ylabel('y')
            zlabel('z')
            view([10,30])
        end
    end

end
